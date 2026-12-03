import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Why a health check failed, so the UI can explain it in plain words.
enum HealthFailure {
  /// Nothing answered in time (wrong address, server stopped, firewall, client isolation).
  timeout,

  /// Something answered but refused the connection or the request failed at socket level.
  unreachable,

  /// A web server answered, but it is not the BoardMap API.
  notBoardMap,

  /// The BoardMap API answered but cannot reach its PostgreSQL database.
  databaseOffline,
}

class HealthResult {
  const HealthResult.ok(this.baseUrl, {this.version})
      : failure = null,
        detail = null;
  const HealthResult.failed(this.baseUrl, this.failure, [this.detail]) : version = null;

  final String baseUrl;
  final HealthFailure? failure;
  final String? detail;
  final String? version;

  bool get isOk => failure == null;

  /// The server process is up even if it is not fully usable.
  bool get reachedBoardMap => isOk || failure == HealthFailure.databaseOffline;
}

/// Checks one base URL. Never throws.
///
/// Uses `/api/v1/server-info`, which identifies the service and reports the database.
/// With [allowLegacy], a backend that predates that endpoint is accepted when its
/// `/health` answers `{"status": "ok"}`; discovery scans pass false so a random server
/// on the network is never mistaken for BoardMap.
Future<HealthResult> checkServerHealth(
  String baseUrl, {
  Duration timeout = const Duration(seconds: 4),
  bool allowLegacy = true,
  http.Client? client,
}) async {
  final owned = client == null;
  final c = client ?? http.Client();
  try {
    final response = await c
        .get(Uri.parse('$baseUrl/api/v1/server-info'), headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (response.statusCode == 200) {
      final body = _json(response.body);
      if (body?['service'] != 'boardmap-api') return HealthResult.failed(baseUrl, HealthFailure.notBoardMap);
      if (body?['database'] != 'ok') return HealthResult.failed(baseUrl, HealthFailure.databaseOffline);
      return HealthResult.ok(baseUrl, version: body?['version'] as String?);
    }
    if (response.statusCode == 404 && allowLegacy) {
      final legacy = await c.get(Uri.parse('$baseUrl/health')).timeout(timeout);
      if (legacy.statusCode == 200 && _json(legacy.body)?['status'] == 'ok') return HealthResult.ok(baseUrl);
    }
    if (response.statusCode == 503) return HealthResult.failed(baseUrl, HealthFailure.databaseOffline);
    return HealthResult.failed(baseUrl, HealthFailure.notBoardMap, 'HTTP ${response.statusCode}');
  } on TimeoutException {
    return HealthResult.failed(baseUrl, HealthFailure.timeout);
  } catch (error) {
    return HealthResult.failed(baseUrl, HealthFailure.unreachable, error.toString());
  } finally {
    if (owned) c.close();
  }
}

Map<String, dynamic>? _json(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}
