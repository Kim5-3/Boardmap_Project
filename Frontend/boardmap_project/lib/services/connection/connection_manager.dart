import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_endpoint.dart';
import 'discovery_web.dart' if (dart.library.io) 'discovery_io.dart' as discovery;
import 'health_check.dart';

enum ConnectionStatus {
  connecting('Connecting…'),
  connected('Connected'),

  /// The device has no network at all.
  disconnected('Disconnected'),

  /// The device is online but the BoardMap server cannot be reached or used.
  serverOffline('Server offline');

  const ConnectionStatus(this.label);
  final String label;
}

/// Finds, verifies and remembers the BoardMap API address.
///
/// Order of attempts on every (re)connect:
/// 1. the last working address, the build-time address (`--dart-define=BOARDMAP_API_URL`)
///    and recently used addresses, checked in parallel;
/// 2. mDNS/Bonjour discovery of `_boardmap._tcp` (when automatic discovery is on);
/// 3. a quick scan of the phone's Wi-Fi/hotspot subnet for a BoardMap API.
/// The first verified address is saved and used by [BoardMapApi] for every request.
///
/// Reconnects automatically when the network changes, when the app returns to the
/// foreground, when a request fails to reach the server, and on a back-off timer while
/// offline. A permanent HTTPS domain is just another address: enter it (or build with
/// it) and turn automatic discovery off to never look for local servers again.
class ConnectionManager extends ChangeNotifier with WidgetsBindingObserver {
  ConnectionManager._();
  static final ConnectionManager instance = ConnectionManager._();

  /// Optional address compiled into the build, e.g. a hosted HTTPS API.
  static const String buildTimeUrl = String.fromEnvironment('BOARDMAP_API_URL');

  static const _kCurrent = 'boardmap.api.current';
  static const _kRecent = 'boardmap.api.recent';
  static const _kAutoDiscovery = 'boardmap.api.autoDiscovery';
  static const _maxRecent = 5;
  static const _heartbeatInterval = Duration(seconds: 45);
  static const _retryDelays = [5, 10, 20, 40, 60];

  ConnectionStatus _status = ConnectionStatus.connecting;
  late String _baseUrl = _defaultUrl();
  String? _message;
  String? _activity;
  bool _autoDiscovery = true;
  List<String> _recent = const [];
  DateTime? _nextRetryAt;
  DateTime? _lastConnectedAt;

  SharedPreferences? _prefs;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _retryTimer;
  Timer? _heartbeat;
  Timer? _networkDebounce;
  Future<bool>? _inFlight;
  Future<void>? _initializing;
  bool _rerunRequested = false;
  bool _hasNetwork = true;
  bool _foreground = true;
  int _failures = 0;

  // ----- state read by the UI and the API service -----

  ConnectionStatus get status => _status;
  String get baseUrl => _baseUrl;
  bool get isConnected => _status == ConnectionStatus.connected;

  /// Plain-language explanation when not connected.
  String? get message => _message;

  /// What the manager is doing right now ("Searching the local network…").
  String? get activity => _activity;
  bool get autoDiscovery => _autoDiscovery;
  bool get discoverySupported => discovery.discoverySupported;
  List<String> get recentServers => List.unmodifiable(_recent);
  DateTime? get nextRetryAt => _nextRetryAt;
  DateTime? get lastConnectedAt => _lastConnectedAt;

  /// Message used when a request fails because the server could not be reached.
  String get unreachableMessage =>
      _message ??
      'Could not reach the BoardMap server at ${displayApiUrl(_baseUrl)}. '
          '${kIsWeb ? 'Check that the backend is running and allows this page\'s origin (CORS).' : 'Reconnecting…'}';

  // ----- lifecycle -----

  /// Loads the saved address and starts watching the network. Safe to call repeatedly.
  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final saved = _prefs!.getString(_kCurrent);
      if (saved != null && saved.isNotEmpty) _baseUrl = saved;
      _recent = _prefs!.getStringList(_kRecent) ?? const [];
      _autoDiscovery = _prefs!.getBool(_kAutoDiscovery) ?? true;
    } catch (error) {
      debugPrint('BoardMap: saved server settings unavailable ($error)');
    }
    WidgetsBinding.instance.addObserver(this);
    try {
      final connectivity = Connectivity();
      _hasNetwork = _online(await connectivity.checkConnectivity());
      _connectivitySub = connectivity.onConnectivityChanged.listen(_onConnectivityChanged, onError: (_) {});
    } catch (error) {
      debugPrint('BoardMap: network change detection unavailable ($error)');
    }
    unawaited(connect());
  }

  /// Waits (briefly) for a connection attempt that is already running, so a request
  /// made during startup or right after a network change uses the new address.
  Future<void> awaitResolution({Duration timeout = const Duration(seconds: 20)}) async {
    final init = _initializing;
    if (init != null) await init;
    final running = _inFlight;
    if (running == null) return;
    try {
      await running.timeout(timeout);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_status == ConnectionStatus.connected) {
        unawaited(_verifyCurrent());
      } else {
        unawaited(connect());
      }
    } else if (state == AppLifecycleState.paused) {
      _foreground = false;
      _retryTimer?.cancel();
      _heartbeat?.cancel();
      _nextRetryAt = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySub?.cancel();
    _retryTimer?.cancel();
    _heartbeat?.cancel();
    _networkDebounce?.cancel();
    super.dispose();
  }

  // ----- actions -----

  /// (Re)connects. Concurrent calls share one attempt; a call made while an attempt is
  /// running schedules one more attempt afterwards (the network may have changed).
  Future<bool> connect() {
    final running = _inFlight;
    if (running != null) {
      _rerunRequested = true;
      return running;
    }
    final attempt = _connect().whenComplete(() {
      _inFlight = null;
      if (_rerunRequested) {
        _rerunRequested = false;
        unawaited(connect());
      }
    });
    _inFlight = attempt;
    return attempt;
  }

  /// Called by the API service when a request could not reach the server.
  void reportUnreachable() {
    if (_inFlight != null) return;
    if (_status == ConnectionStatus.connected) unawaited(_verifyCurrent());
  }

  /// Checks an address without switching to it.
  Future<HealthResult> test(String input) async {
    final url = normalizeApiUrl(input);
    return checkServerHealth(url);
  }

  /// Verifies [input] and, if it is a BoardMap server, switches to it and saves it.
  /// Returns the check result; the current address is unchanged when it fails.
  Future<HealthResult> useServer(String input) async {
    final url = normalizeApiUrl(input);
    final previous = _status;
    _setActivity('Checking ${displayApiUrl(url)}…');
    final result = await checkServerHealth(url);
    if (result.isOk) {
      _succeed(url);
    } else if (result.failure == HealthFailure.databaseOffline) {
      _baseUrl = url;
      await _save(url);
      _fail(ConnectionStatus.serverOffline, _describe(result));
    } else {
      _status = previous;
      _setActivity(null);
    }
    return result;
  }

  /// Saves [input] without checking it (e.g. a hosted server that is not up yet).
  Future<void> saveWithoutTesting(String input) async {
    _baseUrl = normalizeApiUrl(input);
    await _save(_baseUrl);
    unawaited(connect());
  }

  Future<void> setAutoDiscovery(bool enabled) async {
    _autoDiscovery = enabled;
    notifyListeners();
    try {
      await _prefs?.setBool(_kAutoDiscovery, enabled);
    } catch (_) {}
    if (enabled && _status != ConnectionStatus.connected) unawaited(connect());
  }

  /// Runs local discovery now, even if the current server works, and switches to what
  /// it finds. Returns the address found, or null.
  Future<String?> searchLocalNetwork() async {
    if (!discovery.discoverySupported) return null;
    final previous = _status;
    final found = await _discover();
    if (found != null && found.reachedBoardMap) {
      if (found.isOk) {
        _succeed(found.baseUrl);
      } else {
        _baseUrl = found.baseUrl;
        await _save(found.baseUrl);
        _fail(ConnectionStatus.serverOffline, _describe(found));
      }
      return found.baseUrl;
    }
    _status = previous;
    _setActivity(null);
    return null;
  }

  Future<void> forget(String url) async {
    _recent = [for (final r in _recent) if (r != url) r];
    notifyListeners();
    try {
      await _prefs?.setStringList(_kRecent, _recent);
    } catch (_) {}
  }

  // ----- connection procedure -----

  Future<bool> _connect() async {
    _retryTimer?.cancel();
    _nextRetryAt = null;
    if (!_hasNetwork && !kIsWeb) {
      _fail(
        ConnectionStatus.disconnected,
        'No network connection. Turn on Wi-Fi or mobile data; BoardMap will reconnect automatically.',
        scheduleRetry: false,
      );
      return false;
    }
    _status = ConnectionStatus.connecting;
    _setActivity('Checking ${displayApiUrl(_baseUrl)}…');

    // 1. Addresses we already know, in priority order, checked in parallel.
    final known = _knownCandidates();
    final results = await Future.wait(known.map((url) => checkServerHealth(url)));
    for (final result in results) {
      if (result.isOk) {
        _succeed(result.baseUrl);
        return true;
      }
    }
    HealthResult? best = results.firstWhere((r) => r.reachedBoardMap, orElse: () => results.first);

    // 2 + 3. Local discovery.
    if (_autoDiscovery && discovery.discoverySupported) {
      final found = await _discover();
      if (found != null && found.isOk) {
        _succeed(found.baseUrl);
        return true;
      }
      if (found != null) best = found;
      if (found == null && !best.reachedBoardMap) {
        _fail(ConnectionStatus.serverOffline, await _notFoundMessage());
        return false;
      }
    }
    if (best.reachedBoardMap && best.baseUrl != _baseUrl) {
      _baseUrl = best.baseUrl;
      await _save(best.baseUrl);
    }
    _fail(ConnectionStatus.serverOffline, _describe(best));
    return false;
  }

  /// mDNS first, then a subnet scan. Returns the best result, or null if nothing found.
  Future<HealthResult?> _discover() async {
    _setActivity('Searching the local network…');
    final announced = await discovery.discoverMdns();
    HealthResult? blocked;
    if (announced.isNotEmpty) {
      final locals = await discovery.localIPv4Addresses();
      // Prefer addresses on the phone's own subnet (the laptop announces every adapter).
      announced.sort((a, b) => (_sameSubnet(a, locals) ? 0 : 1).compareTo(_sameSubnet(b, locals) ? 0 : 1));
      final checks = await Future.wait(announced.map((url) => checkServerHealth(url, allowLegacy: false)));
      for (final result in checks) {
        if (result.isOk) return result;
      }
      for (final result in checks) {
        if (result.reachedBoardMap) return result;
      }
      // Announced but not reachable: firewall or a network that isolates devices.
      blocked = checks.first;
    }
    _setActivity('Scanning this Wi-Fi network for the BoardMap server…');
    final locals = await discovery.localIPv4Addresses();
    if (locals.isEmpty) return blocked;
    final port = Uri.tryParse(_baseUrl)?.port ?? defaultApiPort;
    final ports = {port, defaultApiPort};
    for (final p in ports) {
      final url = await discovery.scanLocalSubnets(locals, port: p);
      if (url != null) return checkServerHealth(url, allowLegacy: false);
    }
    if (blocked != null) {
      return HealthResult.failed(blocked.baseUrl, HealthFailure.timeout, 'announced-but-blocked');
    }
    return null;
  }

  List<String> _knownCandidates() {
    final list = <String>[_baseUrl];
    void add(String? url) {
      if (url == null || url.isEmpty) return;
      try {
        final normalized = normalizeApiUrl(url);
        if (!list.contains(normalized)) list.add(normalized);
      } on FormatException {
        // A malformed build-time value must not break startup.
      }
    }

    add(buildTimeUrl);
    for (final url in _recent) {
      add(url);
    }
    if (!_autoDiscovery) return list.take(1).toList();
    add(_defaultUrl());
    if (!kIsWeb) add('http://10.0.2.2:$defaultApiPort'); // Android emulator → host machine
    return list;
  }

  static String _defaultUrl() {
    if (buildTimeUrl.isNotEmpty) {
      try {
        return normalizeApiUrl(buildTimeUrl);
      } on FormatException {
        // fall through
      }
    }
    if (kIsWeb) {
      // Served from the laptop over the LAN → the API is on the same host.
      final host = Uri.base.host;
      if (host.isNotEmpty && host != 'localhost' && host != '127.0.0.1') return 'http://$host:$defaultApiPort';
    }
    // Uvicorn binds IPv4 loopback; "localhost" can resolve to IPv6 first in browsers.
    return 'http://127.0.0.1:$defaultApiPort';
  }

  // ----- outcomes -----

  void _succeed(String url) {
    final changed = url != _baseUrl;
    _baseUrl = url;
    _status = ConnectionStatus.connected;
    _message = null;
    _activity = null;
    _failures = 0;
    _nextRetryAt = null;
    _lastConnectedAt = DateTime.now();
    _retryTimer?.cancel();
    _startHeartbeat();
    if (changed) debugPrint('BoardMap: connected to $url');
    notifyListeners();
    unawaited(_save(url));
  }

  void _fail(ConnectionStatus status, String message, {bool scheduleRetry = true}) {
    _status = status;
    _message = message;
    _activity = null;
    _heartbeat?.cancel();
    _failures++;
    _retryTimer?.cancel();
    _nextRetryAt = null;
    if (scheduleRetry && _foreground) {
      final seconds = _retryDelays[math.min(_failures - 1, _retryDelays.length - 1)];
      _nextRetryAt = DateTime.now().add(Duration(seconds: seconds));
      _retryTimer = Timer(Duration(seconds: seconds), () => unawaited(connect()));
    }
    notifyListeners();
  }

  void _setActivity(String? activity) {
    _activity = activity;
    if (activity != null && _status != ConnectionStatus.connected) _status = ConnectionStatus.connecting;
    notifyListeners();
  }

  Future<void> _save(String url) async {
    _recent = [url, for (final r in _recent) if (r != url) r].take(_maxRecent).toList();
    try {
      await _prefs?.setString(_kCurrent, url);
      await _prefs?.setStringList(_kRecent, _recent);
    } catch (_) {}
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    if (!_foreground) return;
    _heartbeat = Timer.periodic(_heartbeatInterval, (_) => unawaited(_verifyCurrent()));
  }

  Future<void> _verifyCurrent() async {
    if (_inFlight != null) return;
    final result = await checkServerHealth(_baseUrl, timeout: const Duration(seconds: 5));
    if (result.isOk) {
      if (_status != ConnectionStatus.connected) _succeed(_baseUrl);
      return;
    }
    unawaited(connect());
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final online = _online(results);
    final wasOnline = _hasNetwork;
    _hasNetwork = online;
    _networkDebounce?.cancel();
    if (!online) {
      _fail(
        ConnectionStatus.disconnected,
        'No network connection. Turn on Wi-Fi or mobile data; BoardMap will reconnect automatically.',
        scheduleRetry: false,
      );
      return;
    }
    if (!wasOnline || _status != ConnectionStatus.connected) {
      _setActivity('Network changed. Reconnecting…');
    }
    // Wait for the new network to settle (DHCP, captive portal) before probing.
    _networkDebounce = Timer(const Duration(milliseconds: 1500), () => unawaited(connect()));
  }

  /// True when [url]'s host shares a /24 prefix with one of this device's addresses.
  static bool _sameSubnet(String url, List<String> localAddresses) {
    final host = Uri.tryParse(url)?.host ?? '';
    final dot = host.lastIndexOf('.');
    if (dot < 0) return false;
    final prefix = host.substring(0, dot + 1);
    return localAddresses.any((address) => address.startsWith(prefix));
  }

  static bool _online(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  // ----- messages -----

  Future<String> _notFoundMessage() async {
    final locals = await discovery.localIPv4Addresses();
    if (locals.isEmpty) {
      return 'BoardMap server not found. This phone is not on Wi-Fi or a hotspot, so it cannot reach '
          'a server on your laptop. Join the same Wi-Fi/hotspot as the laptop, or enter the server address.';
    }
    return 'BoardMap server not found on this network. Make sure the laptop is running start_lan.ps1 and is on '
        'the same Wi-Fi/hotspot as this phone. Some school and public Wi-Fi networks block devices from reaching '
        'each other; use a phone hotspot or scan the QR code instead.';
  }

  String _describe(HealthResult result) {
    final where = displayApiUrl(result.baseUrl);
    if (result.detail == 'announced-but-blocked') {
      return 'Found the BoardMap server at $where but could not connect to it. Windows Firewall or this network '
          'is blocking local connections. Set the laptop\'s network to Private and allow Python through the firewall.';
    }
    return switch (result.failure) {
      HealthFailure.databaseOffline =>
        'The BoardMap server at $where is running, but its database is offline. Start PostgreSQL on the laptop.',
      HealthFailure.notBoardMap => 'The server at $where is not a BoardMap server. Check the address.',
      HealthFailure.timeout => isLocalHost(Uri.tryParse(result.baseUrl)?.host ?? '')
          ? 'The BoardMap server at $where did not respond. Check that the laptop is on, the server is running, '
              'and both devices are on the same Wi-Fi/hotspot.'
          : 'The BoardMap server at $where did not respond. It may be down; try again later.',
      HealthFailure.unreachable || null =>
        'Could not reach the BoardMap server at $where. Check that the server is running and the address is correct.',
    };
  }
}
