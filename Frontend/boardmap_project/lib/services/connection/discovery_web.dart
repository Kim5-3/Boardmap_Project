// Browsers cannot send mDNS queries or open raw sockets, so the web build relies on the
// saved address, the build-time address and the page's own host instead.

const bool discoverySupported = false;

Future<List<String>> localIPv4Addresses() async => const [];

Future<List<String>> discoverMdns({Duration timeout = const Duration(seconds: 3)}) async => const [];

Future<String?> scanLocalSubnets(
  List<String> localAddresses, {
  int port = 8000,
  Duration probeTimeout = const Duration(milliseconds: 450),
  int concurrency = 64,
}) async => null;
