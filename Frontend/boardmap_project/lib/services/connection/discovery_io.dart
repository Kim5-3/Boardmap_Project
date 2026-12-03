import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

import 'health_check.dart';

/// Local-network discovery for Android/desktop. See discovery_web.dart for the browser.
const bool discoverySupported = true;

const String _serviceType = '_boardmap._tcp.local';
const MethodChannel _channel = MethodChannel('boardmap/network');

// Cellular, VPN and virtual interfaces never lead to a laptop on the same Wi-Fi.
final RegExp _ignoredInterface = RegExp(r'^(rmnet|ccmni|pdp|v4-rmnet|dummy|tun|ppp|clat|ipsec)', caseSensitive: false);
final RegExp _preferredInterface = RegExp(r'(wlan|wifi|wi-fi|ap\d|swlan|softap|eth|en\d)', caseSensitive: false);

bool _isPrivate(String ip) {
  final p = ip.split('.').map(int.parse).toList();
  return p[0] == 10 || (p[0] == 172 && p[1] >= 16 && p[1] <= 31) || (p[0] == 192 && p[1] == 168);
}

/// Private IPv4 addresses of this device on Wi-Fi / hotspot / Ethernet, best first.
Future<List<String>> localIPv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    final ranked = <(int, String)>[];
    for (final iface in interfaces) {
      if (_ignoredInterface.hasMatch(iface.name)) continue;
      for (final address in iface.addresses) {
        if (!_isPrivate(address.address)) continue;
        ranked.add((_preferredInterface.hasMatch(iface.name) ? 0 : 1, address.address));
      }
    }
    ranked.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final r in ranked) r.$2];
  } catch (_) {
    return const [];
  }
}

/// Many Android phones drop incoming multicast unless an app holds a MulticastLock.
Future<void> _multicastLock(bool enabled) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod<void>('setMulticastLock', {'enabled': enabled});
  } catch (error) {
    debugPrint('BoardMap: multicast lock unavailable ($error)');
  }
}

/// Finds BoardMap servers announced as `_boardmap._tcp` via mDNS/Bonjour.
///
/// Returns candidate base URLs (not yet health-checked). Empty when nothing answered,
/// which is normal on networks that block multicast.
Future<List<String>> discoverMdns({Duration timeout = const Duration(seconds: 3)}) async {
  final found = <String>{};
  // Android and Windows do not support SO_REUSEPORT; the package default would throw.
  final client = MDnsClient(
    rawDatagramSocketFactory: (dynamic host, int port, {bool reuseAddress = true, bool reusePort = false, int ttl = 255}) =>
        RawDatagramSocket.bind(host, port, reuseAddress: true, reusePort: false, ttl: ttl),
  );
  await _multicastLock(true);
  try {
    await client.start();
    final deadline = DateTime.now().add(timeout);
    Duration left() {
      final remaining = deadline.difference(DateTime.now());
      return remaining.isNegative ? Duration.zero : remaining;
    }

    await for (final ptr in client.lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer(_serviceType), timeout: left())) {
      await for (final srv in client.lookup<SrvResourceRecord>(ResourceRecordQuery.service(ptr.domainName), timeout: left())) {
        await for (final ip in client.lookup<IPAddressResourceRecord>(ResourceRecordQuery.addressIPv4(srv.target), timeout: left())) {
          found.add('http://${ip.address.address}:${srv.port}');
        }
      }
    }
  } catch (error) {
    debugPrint('BoardMap: mDNS discovery failed ($error)');
  } finally {
    client.stop();
    await _multicastLock(false);
  }
  return found.toList();
}

/// Looks for a BoardMap API on the /24 subnet of each local address.
///
/// This is the fallback for networks (and Android hotspots) where multicast is blocked.
/// Each host gets a quick TCP probe on [port]; open ports are confirmed with the
/// BoardMap health check so other services are never mistaken for the API.
/// Returns the first verified base URL, or null.
Future<String?> scanLocalSubnets(
  List<String> localAddresses, {
  int port = 8000,
  Duration probeTimeout = const Duration(milliseconds: 450),
  int concurrency = 64,
}) async {
  final own = localAddresses.toSet();
  final hosts = <String>[];
  for (final address in localAddresses) {
    final prefix = address.substring(0, address.lastIndexOf('.'));
    // .1 first: it is the laptop when the laptop shares a hotspot (Windows uses 192.168.137.1).
    for (final last in [1, for (var i = 2; i < 255; i++) i]) {
      final host = '$prefix.$last';
      if (!own.contains(host) && !hosts.contains(host)) hosts.add(host);
    }
  }
  var next = 0;
  String? result;

  Future<void> worker() async {
    while (result == null && next < hosts.length) {
      final host = hosts[next++];
      try {
        final socket = await Socket.connect(host, port, timeout: probeTimeout);
        socket.destroy();
      } catch (_) {
        continue;
      }
      final health = await checkServerHealth('http://$host:$port', allowLegacy: false, timeout: const Duration(seconds: 2));
      if (health.reachedBoardMap) result ??= health.baseUrl;
    }
  }

  await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
  return result;
}
