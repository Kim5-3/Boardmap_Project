/// Parsing and normalising BoardMap API addresses.
///
/// An address is always stored as a base URL without a trailing slash, e.g.
/// `http://192.168.1.42:8000` (local laptop) or `https://api.boardmap.example`
/// (hosted). Everything else in the app builds request URLs from that base, so moving
/// from a LAN IP to a permanent HTTPS domain is only a change of this one value.
library;

/// Default port of the BoardMap API (uvicorn in start_lan.ps1).
const int defaultApiPort = 8000;

/// Custom QR scheme, e.g. `boardmap://connect?url=http%3A%2F%2F192.168.1.42%3A8000`.
const String qrScheme = 'boardmap';

final RegExp _ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');

bool isIPv4(String host) {
  final match = _ipv4.firstMatch(host);
  return match != null && List.generate(4, (i) => int.parse(match.group(i + 1)!)).every((part) => part <= 255);
}

/// True for addresses that only work on a local network (or this device).
bool isLocalHost(String host) {
  final h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local') || h == '10.0.2.2') return true;
  if (!isIPv4(h)) return false;
  final p = h.split('.').map(int.parse).toList();
  return p[0] == 10 || p[0] == 127 || (p[0] == 172 && p[1] >= 16 && p[1] <= 31) || (p[0] == 192 && p[1] == 168);
}

/// Turns what a person types (or a QR code holds) into a normalised base URL.
///
/// * `192.168.1.42` → `http://192.168.1.42:8000` (local addresses default to HTTP and port 8000)
/// * `192.168.1.42:9000` → `http://192.168.1.42:9000`
/// * `api.boardmap.example` → `https://api.boardmap.example` (public names default to HTTPS)
/// * `http://x/` and `https://x/api/` keep their scheme and drop the trailing slash
///
/// Throws [FormatException] with a readable message when the input is not usable.
String normalizeApiUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Enter the server address, for example 192.168.1.42.');
  if (text.contains(' ')) throw const FormatException('The address cannot contain spaces.');
  final hasScheme = text.contains('://');
  if (!hasScheme) {
    final host = text.split(RegExp(r'[:/]')).first;
    text = '${isLocalHost(host) || isIPv4(host) ? 'http' : 'https'}://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) throw const FormatException('That does not look like a server address.');
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw const FormatException('The address must start with http:// or https://.');
  }
  // A bare local address with no port almost always means the default uvicorn port.
  final port = !uri.hasPort && !hasScheme && isLocalHost(uri.host) ? defaultApiPort : null;
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final normalized = Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: port ?? (uri.hasPort ? uri.port : null),
    path: path,
  );
  return normalized.toString();
}

/// Reads a BoardMap address from a scanned QR code.
///
/// Accepted payloads: a plain URL (what the backend's /connect page shows),
/// `boardmap://connect?url=...`, or JSON such as `{"boardmap_api": "http://..."}`.
String parseConnectionQr(String raw) {
  final text = raw.trim();
  if (text.startsWith('{')) {
    final match = RegExp(r'"(?:boardmap_api|api_url|url)"\s*:\s*"([^"]+)"').firstMatch(text);
    if (match != null) return normalizeApiUrl(match.group(1)!);
    throw const FormatException('This QR code does not contain a BoardMap server address.');
  }
  final uri = Uri.tryParse(text);
  if (uri != null && uri.scheme == qrScheme) {
    final url = uri.queryParameters['url'];
    if (url == null || url.isEmpty) throw const FormatException('This BoardMap QR code has no server address.');
    return normalizeApiUrl(url);
  }
  try {
    return normalizeApiUrl(text);
  } on FormatException {
    throw const FormatException('This QR code does not contain a BoardMap server address.');
  }
}

/// Short label for showing an address in the UI ("192.168.1.42:8000", "api.boardmap.example").
String displayApiUrl(String baseUrl) {
  final uri = Uri.tryParse(baseUrl);
  if (uri == null) return baseUrl;
  return '${uri.host}${uri.hasPort ? ':${uri.port}' : ''}${uri.path}';
}
