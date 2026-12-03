import 'dart:convert';
import 'dart:io';

import 'package:boardmap_project/services/connection/api_endpoint.dart';
import 'package:boardmap_project/services/connection/connection_manager.dart';
import 'package:boardmap_project/services/connection/discovery_io.dart' as discovery;
import 'package:boardmap_project/services/connection/health_check.dart';
import 'package:boardmap_project/widgets/connection_status_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A tiny stand-in for the FastAPI server on 127.0.0.1.
Future<HttpServer> fakeBoardMap({String database = 'ok', String service = 'boardmap-api'}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    final body = request.uri.path == '/api/v1/server-info'
        ? jsonEncode({'service': service, 'version': '1.0.0', 'api_version': 1, 'database': database})
        : jsonEncode({'detail': 'Not Found'});
    request.response
      ..statusCode = request.uri.path == '/api/v1/server-info' ? 200 : 404
      ..headers.contentType = ContentType.json
      ..write(body)
      ..close();
  });
  return server;
}

void main() {
  testWidgets('status banner renders above the Navigator without crashing', (tester) async {
    // Regression: a Tooltip in the banner threw "No Overlay widget found".
    final key = GlobalKey<NavigatorState>();
    var opened = false;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      builder: (context, child) => ConnectionStatusBanner(
        navigatorKey: key,
        onOpenSettings: (_) => opened = true,
        child: child!,
      ),
      home: const Scaffold(body: Text('home')),
    ));
    expect(ConnectionManager.instance.status, isNot(ConnectionStatus.connected));
    expect(tester.takeException(), isNull);
    expect(find.text('home'), findsOneWidget);
    // Nothing focusable in the first frame (web focus crash before the first layout).
    expect(find.text('Settings'), findsNothing);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // banner's AnimatedSize
    await tester.tap(find.text('Settings'));
    expect(opened, isTrue);
  });

  group('normalizeApiUrl', () {
    test('bare LAN IP gets http and the default port', () {
      expect(normalizeApiUrl('192.168.1.42'), 'http://192.168.1.42:8000');
      expect(normalizeApiUrl(' 10.0.0.5:9000 '), 'http://10.0.0.5:9000');
    });
    test('public names default to https without a port', () {
      expect(normalizeApiUrl('api.boardmap.example'), 'https://api.boardmap.example');
    });
    test('explicit URLs keep scheme/port and lose trailing slashes', () {
      expect(normalizeApiUrl('http://192.168.1.42:8000/'), 'http://192.168.1.42:8000');
      expect(normalizeApiUrl('https://example.com/boardmap/'), 'https://example.com/boardmap');
    });
    test('rejects unusable input with a readable message', () {
      expect(() => normalizeApiUrl(''), throwsFormatException);
      expect(() => normalizeApiUrl('ftp://x'), throwsFormatException);
      expect(() => normalizeApiUrl('192.168 .1.1'), throwsFormatException);
    });
  });

  group('parseConnectionQr', () {
    test('accepts plain URLs, boardmap:// links and JSON', () {
      expect(parseConnectionQr('http://192.168.137.1:8000'), 'http://192.168.137.1:8000');
      expect(parseConnectionQr('boardmap://connect?url=${Uri.encodeComponent('http://192.168.1.9:8000')}'),
          'http://192.168.1.9:8000');
      expect(parseConnectionQr('{"boardmap_api": "https://api.boardmap.example"}'), 'https://api.boardmap.example');
    });
    test('rejects QR codes without an address', () {
      expect(() => parseConnectionQr('{"wifi": "x"}'), throwsFormatException);
      expect(() => parseConnectionQr('boardmap://connect'), throwsFormatException);
    });
  });

  group('checkServerHealth', () {
    MockClient respond(int status, Map<String, Object?> body) =>
        MockClient((_) async => http.Response(jsonEncode(body), status));

    test('ok for a BoardMap server', () async {
      final r = await checkServerHealth('http://x', client: respond(200, {'service': 'boardmap-api', 'database': 'ok'}));
      expect(r.isOk, isTrue);
    });
    test('database offline is reachable but not ok', () async {
      final r = await checkServerHealth('http://x', client: respond(200, {'service': 'boardmap-api', 'database': 'unavailable'}));
      expect(r.failure, HealthFailure.databaseOffline);
      expect(r.reachedBoardMap, isTrue);
    });
    test('another web server is not mistaken for BoardMap', () async {
      final r = await checkServerHealth('http://x', client: respond(200, {'status': 'ok'}));
      expect(r.failure, HealthFailure.notBoardMap);
    });
    test('older backend accepted via /health only when allowed', () async {
      final client = MockClient((req) async => req.url.path == '/health'
          ? http.Response('{"status":"ok"}', 200)
          : http.Response('{"detail":"Not Found"}', 404));
      expect((await checkServerHealth('http://x', client: client)).isOk, isTrue);
      expect((await checkServerHealth('http://x', client: client, allowLegacy: false)).isOk, isFalse);
    });
    test('connection errors are classified, not thrown', () async {
      final client = MockClient((_) async => throw http.ClientException('refused'));
      expect((await checkServerHealth('http://x', client: client)).failure, HealthFailure.unreachable);
    });
  });

  group('real network', () {
    late HttpServer server;
    setUp(() async {
      // flutter_test replaces HttpClient with a mock that answers 400; use real sockets here.
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      server = await fakeBoardMap();
    });
    tearDown(() => server.close(force: true));

    test('subnet scan finds the API and skips this device\'s own address', () async {
      final found = await discovery.scanLocalSubnets(['127.0.0.77'], port: server.port);
      expect(found, 'http://127.0.0.1:${server.port}');
    });

    test('subnet scan ignores a non-BoardMap server on the port', () async {
      final other = await fakeBoardMap(service: 'something-else');
      addTearDown(() => other.close(force: true));
      final found = await discovery.scanLocalSubnets(['127.0.0.77'], port: other.port);
      expect(found, isNull);
    });

    test('manager connects to the saved address, then reports Server offline when it stops', () async {
      final port = server.port;
      final url = 'http://127.0.0.1:$port';
      SharedPreferences.setMockInitialValues({
        'boardmap.api.current': url,
        'boardmap.api.autoDiscovery': false,
      });
      final manager = ConnectionManager.instance;
      await manager.initialize();
      await manager.awaitResolution();
      expect(manager.status, ConnectionStatus.connected);
      expect(manager.baseUrl, url);

      await server.close(force: true);
      expect(await manager.connect(), isFalse);
      expect(manager.status, ConnectionStatus.serverOffline);
      expect(manager.message, contains('127.0.0.1:$port'));
      expect(manager.nextRetryAt, isNotNull);

      // Back online: a manual address change is verified and saved.
      final restarted = await fakeBoardMap();
      addTearDown(() => restarted.close(force: true));
      final result = await manager.useServer('127.0.0.1:${restarted.port}');
      expect(result.isOk, isTrue);
      expect(manager.status, ConnectionStatus.connected);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('boardmap.api.current'), 'http://127.0.0.1:${restarted.port}');
      expect(manager.recentServers.first, 'http://127.0.0.1:${restarted.port}');
      manager.didChangeAppLifecycleState(AppLifecycleState.paused); // stop timers
    });
  });
}
