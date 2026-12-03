import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../services/connection/connection_manager.dart';
import 'ui.dart';

({BmTone tone, IconData icon}) _look(ConnectionStatus status) =>
    switch (status) {
      ConnectionStatus.connected => (
        tone: BmTone.success,
        icon: Icons.cloud_done_outlined,
      ),
      ConnectionStatus.connecting => (tone: BmTone.info, icon: Icons.sync),
      ConnectionStatus.disconnected => (
        tone: BmTone.neutral,
        icon: Icons.wifi_off,
      ),
      ConnectionStatus.serverOffline => (
        tone: BmTone.error,
        icon: Icons.cloud_off_outlined,
      ),
    };

/// Small badge with the connection state (icon + text, never color alone).
class ConnectionStatusBadge extends StatelessWidget {
  const ConnectionStatusBadge({super.key, required this.status});
  final ConnectionStatus status;

  @override
  Widget build(BuildContext context) {
    final look = _look(status);
    return StatusBadge(label: status.label, tone: look.tone, icon: look.icon);
  }
}

/// App-wide strip above every screen that appears when the server is not usable.
///
/// Hidden while connected; shows "Connected" for a moment after recovering.
/// Placed by `MaterialApp.builder`, so it uses [navigatorKey] to open settings.
class ConnectionStatusBanner extends StatefulWidget {
  const ConnectionStatusBanner({
    super.key,
    required this.child,
    required this.navigatorKey,
    required this.onOpenSettings,
  });
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final void Function(NavigatorState navigator) onOpenSettings;

  @override
  State<ConnectionStatusBanner> createState() => _ConnectionStatusBannerState();
}

class _ConnectionStatusBannerState extends State<ConnectionStatusBanner> {
  final _manager = ConnectionManager.instance;
  bool _showRecovered = false;
  Timer? _hideRecovered;
  Timer? _tick;

  // The banner waits for the app's first frame. Its Settings button is focusable, and on
  // web the browser can hand the page focus before that first layout: Flutter then looks
  // for something to focus, finds the not-yet-laid-out button and throws
  // "RenderBox was not laid out" (didChangeViewFocus).
  bool _afterFirstFrame = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _afterFirstFrame = true);
    });
    _manager.addListener(_changed);
    // Refreshes the "retrying in Ns" countdown.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _manager.nextRetryAt != null) setState(() {});
    });
  }

  // True after a Disconnected/Server offline state, so recovery shows "Connected" briefly.
  bool _hadProblem = false;

  void _changed() {
    final now = _manager.status;
    if (now == ConnectionStatus.disconnected ||
        now == ConnectionStatus.serverOffline) {
      _hadProblem = true;
    }
    if (now == ConnectionStatus.connected && _hadProblem) {
      _hadProblem = false;
      _showRecovered = true;
      _hideRecovered?.cancel();
      _hideRecovered = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showRecovered = false);
      });
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _manager.removeListener(_changed);
    _hideRecovered?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _text() {
    final status = _manager.status;
    if (status == ConnectionStatus.connected) {
      return 'Connected to BoardMap server';
    }
    if (status == ConnectionStatus.connecting) {
      return _manager.activity ?? 'Connecting to BoardMap server…';
    }
    final retry = _manager.nextRetryAt;
    final seconds = retry?.difference(DateTime.now()).inSeconds;
    final suffix = seconds != null && seconds > 0
        ? ' Retrying in ${seconds}s.'
        : '';
    return '${_manager.message ?? status.label}$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final status = _manager.status;
    final visible =
        _afterFirstFrame &&
        (status != ConnectionStatus.connected || _showRecovered);
    final padding = MediaQuery.paddingOf(context);
    final content = visible
        ? _bar(context, status, padding.top)
        : const SizedBox.shrink();
    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: content,
        ),
        Expanded(
          // Same widget either way (only removeTop changes), so showing or hiding the
          // banner does not move the whole app to a new place in the tree.
          // When visible, the banner already covers the status bar area.
          child: MediaQuery.removePadding(
            context: context,
            removeTop: visible,
            child: widget.child,
          ),
        ),
      ],
    );
  }

  Widget _bar(BuildContext context, ConnectionStatus status, double topInset) {
    final theme = Theme.of(context);
    final look = _look(status);
    final colors = switch (look.tone) {
      BmTone.success => (
        bg: theme.brightness == Brightness.dark
            ? const Color(0xFF0E3B2A)
            : BmColors.successLight,
        fg: theme.brightness == Brightness.dark
            ? const Color(0xFF8EE3BC)
            : BmColors.successText,
      ),
      BmTone.error => (
        bg: theme.colorScheme.errorContainer,
        fg: theme.colorScheme.onErrorContainer,
      ),
      BmTone.info => (
        bg: theme.brightness == Brightness.dark
            ? const Color(0xFF173252)
            : BmColors.infoLight,
        fg: theme.brightness == Brightness.dark
            ? const Color(0xFFB4D2F2)
            : BmColors.infoText,
      ),
      _ => (
        bg: theme.colorScheme.surfaceContainerHighest,
        fg: theme.colorScheme.onSurfaceVariant,
      ),
    };
    final busy = status == ConnectionStatus.connecting;
    return Material(
      color: colors.bg,
      child: Semantics(
        liveRegion: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            BmSpace.md,
            topInset + BmSpace.xs,
            BmSpace.xs,
            BmSpace.xs,
          ),
          child: Row(
            children: [
              busy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.fg,
                      ),
                    )
                  : Icon(look.icon, size: 20, color: colors.fg),
              const SizedBox(width: BmSpace.sm),
              Expanded(
                child: Text(
                  _text(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.fg,
                    height: 1.35,
                  ),
                ),
              ),
              if (status == ConnectionStatus.serverOffline ||
                  status == ConnectionStatus.disconnected)
                TextButton(
                  onPressed: _manager.connect,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.fg,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Retry'),
                ),
              // The banner sits above the Navigator, where there is no Overlay, so nothing
              // here may use a Tooltip (IconButton.tooltip would throw "No Overlay widget found").
              if (status != ConnectionStatus.connected && !kIsWeb)
                Semantics(
                  button: true,
                  label: 'Server settings',
                  excludeSemantics: true,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.fg,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      final navigator = widget.navigatorKey.currentState;
                      if (navigator != null) widget.onOpenSettings(navigator);
                    },
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('Settings'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
