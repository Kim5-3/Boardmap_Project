import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../services/connection/api_endpoint.dart';
import '../services/connection/connection_manager.dart';
import '../services/connection/health_check.dart';
import '../widgets/connection_status_banner.dart';
import '../widgets/ui.dart';
import 'qr_scan_screen.dart';

/// Lets people see the connection state and choose the BoardMap server: automatically,
/// by QR code, or by typing an address (a LAN IP or a hosted HTTPS domain).
class ServerSettingsScreen extends StatefulWidget {
  const ServerSettingsScreen({super.key});

  static const routeName = '/server-settings';

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerSettingsScreen()));

  @override
  State<ServerSettingsScreen> createState() => _ServerSettingsScreenState();
}

class _ServerSettingsScreenState extends State<ServerSettingsScreen> {
  final _manager = ConnectionManager.instance;
  final _address = TextEditingController();
  String? _fieldError;
  ({BmTone tone, String text})? _result;
  bool _busy = false;
  String? _unverified; // address that failed its check; offered "Save anyway"

  @override
  void initState() {
    super.initState();
    _address.text = _manager.baseUrl;
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  String? _normalizedInput() {
    try {
      final url = normalizeApiUrl(_address.text);
      setState(() => _fieldError = null);
      return url;
    } on FormatException catch (error) {
      setState(() => _fieldError = error.message);
      return null;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = null;
      _unverified = null;
    });
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(BmTone tone, String text) {
    if (mounted) setState(() => _result = (tone: tone, text: text));
  }

  String _explain(HealthResult result) => switch (result.failure) {
    null => 'BoardMap server found${result.version == null ? '' : ' (version ${result.version})'}.',
    HealthFailure.databaseOffline => 'The server is running, but its database is offline. Start PostgreSQL on the laptop.',
    HealthFailure.notBoardMap => 'Something answered at this address, but it is not a BoardMap server.',
    HealthFailure.timeout => 'No response. Check the address, that the server is running, and that both devices '
        'are on the same Wi-Fi/hotspot (and Windows Firewall allows it).',
    HealthFailure.unreachable => 'Could not connect to this address. Check that the server is running and the address is correct.',
  };

  Future<void> _test() => _run(() async {
    final url = _normalizedInput();
    if (url == null) return;
    _address.text = url;
    final result = await _manager.test(url);
    _show(result.isOk ? BmTone.success : BmTone.error, _explain(result));
  });

  Future<void> _save([String? value]) => _run(() async {
    if (value != null) _address.text = value;
    final url = _normalizedInput();
    if (url == null) return;
    _address.text = url;
    final result = await _manager.useServer(url);
    if (result.isOk) {
      _show(BmTone.success, 'Connected to ${displayApiUrl(url)}. This address is saved for next time.');
    } else if (result.failure == HealthFailure.databaseOffline) {
      _show(BmTone.warning, '${_explain(result)} The address is saved.');
    } else {
      _show(BmTone.error, _explain(result));
      if (mounted) setState(() => _unverified = url);
    }
  });

  Future<void> _saveAnyway() => _run(() async {
    final url = _unverified;
    if (url == null) return;
    await _manager.saveWithoutTesting(url);
    _show(BmTone.info, 'Saved ${displayApiUrl(url)}. BoardMap will keep trying to connect.');
  });

  Future<void> _scan() async {
    final url = await QrScanScreen.scan(context);
    if (url != null) await _save(url);
  }

  Future<void> _search() => _run(() async {
    final found = await _manager.searchLocalNetwork();
    if (found == null) {
      _show(BmTone.error, 'No BoardMap server found on this network. Make sure the laptop is running start_lan.ps1 '
          'on the same Wi-Fi/hotspot. Some public or school networks block devices from reaching each other; '
          'try a phone hotspot or scan the QR code.');
    } else {
      _address.text = found;
      _show(_manager.isConnected ? BmTone.success : BmTone.warning,
          _manager.isConnected ? 'Found and connected to ${displayApiUrl(found)}.' : (_manager.message ?? 'Found ${displayApiUrl(found)}.'));
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Server settings')),
      body: ListenableBuilder(
        listenable: _manager,
        builder: (context, _) => PageBody(maxWidth: 640, children: [
          _StatusCard(manager: _manager),
          const SizedBox(height: BmSpace.lg),
          SectionHeader(title: 'Server address', subtitle: 'A local address like 192.168.1.42 or a hosted address like https://api.example.com.'),
          const SizedBox(height: BmSpace.sm),
          TextField(
            controller: _address,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Server address',
              hintText: '192.168.1.42:8000',
              prefixIcon: const Icon(Icons.dns_outlined),
              errorText: _fieldError,
              helperText: 'Local addresses use http and port 8000 unless you type them.',
            ),
          ),
          const SizedBox(height: BmSpace.sm),
          Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
            FilledButton.icon(onPressed: _busy ? null : () => _save(), icon: const Icon(Icons.save_outlined), label: const Text('Save and connect')),
            OutlinedButton.icon(onPressed: _busy ? null : _test, icon: const Icon(Icons.network_check), label: const Text('Test')),
            OutlinedButton.icon(onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan QR code')),
          ]),
          if (_busy) ...[
            const SizedBox(height: BmSpace.sm),
            const LinearProgressIndicator(),
          ],
          if (_result != null) ...[
            const SizedBox(height: BmSpace.sm),
            InlineNotice(
              message: _result!.text,
              tone: _result!.tone,
              action: _unverified == null
                  ? null
                  : TextButton(onPressed: _busy ? null : _saveAnyway, child: const Text('Save anyway')),
            ),
          ],
          if (_manager.discoverySupported) ...[
            const SizedBox(height: BmSpace.lg),
            SectionHeader(title: 'Automatic discovery', subtitle: 'Finds the BoardMap server on your Wi-Fi or hotspot when its address changes.'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Find the server automatically'),
              subtitle: const Text('Turn off to always use the saved address only (for a hosted server).'),
              value: _manager.autoDiscovery,
              onChanged: _busy ? null : _manager.setAutoDiscovery,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _search,
                icon: const Icon(Icons.wifi_find_outlined),
                label: const Text('Search this network now'),
              ),
            ),
          ],
          if (_manager.recentServers.isNotEmpty) ...[
            const SizedBox(height: BmSpace.lg),
            const SectionHeader(title: 'Recent servers'),
            for (final url in _manager.recentServers)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(url == _manager.baseUrl ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: theme.colorScheme.primary),
                title: Text(displayApiUrl(url)),
                subtitle: Text(url.startsWith('https') ? 'Secure (HTTPS)' : 'Local network (HTTP)'),
                onTap: _busy ? null : () => _save(url),
                trailing: IconButton(
                  tooltip: 'Remove',
                  onPressed: _busy || url == _manager.baseUrl ? null : () => _manager.forget(url),
                  icon: const Icon(Icons.close),
                ),
              ),
          ],
          const SizedBox(height: BmSpace.lg),
          const _HelpCard(),
        ]),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.manager});
  final ConnectionManager manager;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = manager.status;
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ConnectionStatusBadge(status: status),
          const Spacer(),
          if (status != ConnectionStatus.connecting)
            TextButton.icon(onPressed: manager.connect, icon: const Icon(Icons.refresh), label: const Text('Reconnect')),
        ]),
        const SizedBox(height: BmSpace.sm),
        Text(displayApiUrl(manager.baseUrl), style: theme.textTheme.titleMedium),
        if (manager.activity != null) ...[
          const SizedBox(height: BmSpace.xxs),
          Text(manager.activity!, style: theme.textTheme.bodyMedium),
        ] else if (manager.message != null) ...[
          const SizedBox(height: BmSpace.xxs),
          Text(manager.message!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ]),
    );
  }
}

class _HelpCard extends StatelessWidget {
  const _HelpCard();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5);
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionHeader(title: 'Can\'t connect?'),
        const SizedBox(height: BmSpace.xs),
        Text(
          '• Start the server on the laptop with start_lan.ps1. It prints the address and a QR code.\n'
          '• Put the phone and the laptop on the same Wi-Fi, or connect one to the other\'s hotspot.\n'
          '• On the laptop, set the Wi-Fi network to Private and allow Python through Windows Firewall.\n'
          '• School, office and public Wi-Fi often block devices from reaching each other. Use a phone hotspot instead.',
          style: style,
        ),
      ]),
    );
  }
}
