import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// A place found by searching a name or address.
class GeocodedPlace {
  const GeocodedPlace({required this.label, required this.point});
  final String label;
  final LatLng point;
}

/// Place search and address lookup through OpenStreetMap Nominatim.
///
/// Nominatim's usage policy allows light use (at most one request per second, no
/// autocomplete, attribution to OpenStreetMap). BoardMap only calls it when a user presses
/// Search or confirms a pin. High-traffic deployments should host their own geocoder.
class GeocodingService {
  GeocodingService._();
  static DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<void> _respectRateLimit() async {
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastRequest);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    _lastRequest = DateTime.now();
  }

  /// Searches near Cabadbaran City first, then the rest of the Philippines.
  static Future<List<GeocodedPlace>> search(String query) async {
    final text = query.trim();
    if (text.length < 3) return const [];
    await _respectRateLimit();
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': text,
      'format': 'jsonv2',
      'limit': '6',
      'countrycodes': 'ph',
      // Prefer results around Cabadbaran City without excluding the rest of the country.
      'viewbox': '125.40,9.25,125.70,9.00',
      'accept-language': 'en',
    });
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('Place search is unavailable right now (${response.statusCode}).');
    }
    final rows = jsonDecode(response.body) as List;
    return rows
        .whereType<Map<String, dynamic>>()
        .map((row) {
          final lat = double.tryParse('${row['lat']}');
          final lon = double.tryParse('${row['lon']}');
          if (lat == null || lon == null) return null;
          return GeocodedPlace(label: row['display_name'] as String? ?? text, point: LatLng(lat, lon));
        })
        .whereType<GeocodedPlace>()
        .toList();
  }

  /// A readable address for a confirmed pin, or null when none is available.
  static Future<String?> reverse(LatLng point) async {
    await _respectRateLimit();
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'lat': point.latitude.toStringAsFixed(6),
      'lon': point.longitude.toStringAsFixed(6),
      'format': 'jsonv2',
      'zoom': '18',
      'accept-language': 'en',
    });
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;
      return (jsonDecode(response.body) as Map<String, dynamic>)['display_name'] as String?;
    } catch (_) {
      return null;
    }
  }
}

/// Reads coordinates typed by a user or copied from Google Maps.
///
/// Accepts "9.1234, 125.5398", "9.1234 125.5398", Google Maps links containing
/// "@9.1234,125.5398" or "q=9.1234,125.5398", and "!3d9.1234!4d125.5398" segments.
LatLng? parseCoordinates(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final patterns = [
    RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)'),
    RegExp(r'@(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)'),
    RegExp(r'[?&](?:q|query|ll|destination)=(-?\d+(?:\.\d+)?)(?:,|%2C)\s*(-?\d+(?:\.\d+)?)'),
    RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[,;\s]\s*(-?\d+(?:\.\d+)?)\s*$'),
  ];
  for (final pattern in patterns) {
    final match = pattern.firstMatch(text);
    if (match == null) continue;
    final lat = double.tryParse(match.group(1)!);
    final lon = double.tryParse(match.group(2)!);
    if (lat != null && lon != null && validCoordinates(lat, lon)) return LatLng(lat, lon);
  }
  return null;
}

bool validCoordinates(double lat, double lon) =>
    lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;

/// Rough bounds of Cabadbaran City, used to warn (not block) when a pin looks far away.
bool nearCabadbaran(LatLng point) =>
    point.latitude > 8.95 && point.latitude < 9.30 && point.longitude > 125.35 && point.longitude < 125.75;
