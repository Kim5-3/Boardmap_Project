import 'package:web/web.dart' as web;

/// Browsers expose geolocation only on https:// pages and on localhost.
/// Opening the app at http://192.168.x.x makes every location request fail.
bool isInsecureWebContext() => !web.window.isSecureContext;

void openBoardMapDirections(double fromLat, double fromLng, double toLat, double toLng) {
  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'origin': '$fromLat,$fromLng',
    'destination': '$toLat,$toLng',
    'travelmode': 'walking',
  });
  web.window.open(uri.toString(), '_blank');
}

void openExternalUrl(String url) {
  web.window.open(url, '_blank');
}
