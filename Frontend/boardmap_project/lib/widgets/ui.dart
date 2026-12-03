import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart' show formatShortDate;
import '../services/api_service.dart';

/// Reusable BoardMap building blocks. Prefer these over one-off styling in screens.

enum BmTone { neutral, primary, success, warning, error, info }

({Color background, Color foreground}) _toneColors(BuildContext context, BmTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (tone) {
    BmTone.primary => (background: scheme.primaryContainer, foreground: scheme.onPrimaryContainer),
    BmTone.success => dark
        ? (background: const Color(0xFF0E3B2A), foreground: const Color(0xFF8EE3BC))
        : (background: BmColors.successLight, foreground: BmColors.successText),
    BmTone.warning => (background: scheme.tertiaryContainer, foreground: scheme.onTertiaryContainer),
    BmTone.error => (background: scheme.errorContainer, foreground: scheme.onErrorContainer),
    BmTone.info => dark
        ? (background: const Color(0xFF173252), foreground: const Color(0xFFB4D2F2))
        : (background: BmColors.infoLight, foreground: BmColors.infoText),
    BmTone.neutral => (background: scheme.surfaceContainerHighest, foreground: scheme.onSurfaceVariant),
  };
}

/// A status label that never relies on color alone: it always shows an icon and text.
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.label, required this.tone, this.icon, this.dense = false});
  final String label;
  final BmTone tone;
  final IconData? icon;
  final bool dense;

  /// Badge for a listing status as shown to owners and administrators.
  factory StatusBadge.listing(String status, {Key? key, bool dense = false}) => switch (status) {
    'Approved' || 'Active' => StatusBadge(key: key, label: 'Approved', tone: BmTone.success, icon: Icons.verified_outlined, dense: dense),
    'Pending' => StatusBadge(key: key, label: 'Pending review', tone: BmTone.warning, icon: Icons.schedule, dense: dense),
    'Rejected' => StatusBadge(key: key, label: 'Needs changes', tone: BmTone.error, icon: Icons.report_outlined, dense: dense),
    'Suspended' => StatusBadge(key: key, label: 'Suspended', tone: BmTone.error, icon: Icons.block, dense: dense),
    'Unavailable' => StatusBadge(key: key, label: 'Paused', tone: BmTone.neutral, icon: Icons.pause_circle_outline, dense: dense),
    'Draft' => StatusBadge(key: key, label: 'Draft', tone: BmTone.neutral, icon: Icons.edit_note, dense: dense),
    _ => StatusBadge(key: key, label: status, tone: BmTone.neutral, dense: dense),
  };

  @override
  Widget build(BuildContext context) {
    final colors = _toneColors(context, tone);
    return Semantics(
      label: 'Status: $label',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3 : 5),
        decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(BmRadius.pill)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 14 : 16, color: colors.foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: dense ? 12 : 13, fontWeight: FontWeight.w600, color: colors.foreground),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Top-of-page title with optional subtitle and actions; wraps on narrow screens.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: theme.textTheme.headlineSmall)),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ],
    );
    if (actions.isEmpty) return heading;
    return Wrap(
      spacing: BmSpace.md,
      runSpacing: BmSpace.sm,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: heading),
        Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: actions),
      ],
    );
  }
}

/// Heading for a section inside a page or card.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.subtitle, this.action, this.icon});
  final String title;
  final String? subtitle;
  final Widget? action;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: BmSpace.xs),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(title, style: theme.textTheme.titleLarge)),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: theme.textTheme.bodySmall),
              ),
          ]),
        ),
        ?action,
      ],
    );
  }
}

/// White bordered surface used for page sections.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.padding = const EdgeInsets.all(BmSpace.lg), this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// One headline number with a label and a short explanation.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
    this.tone = BmTone.primary,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final String? caption;
  final BmTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = _toneColors(context, tone);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(BmSpace.md + 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(BmRadius.md)),
              child: Icon(icon, color: colors.foreground),
            ),
            const SizedBox(width: BmSpace.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: theme.textTheme.labelMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                if (caption != null)
                  Text(caption!, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Friendly message for an empty list, with an optional next step.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action, this.compact = false});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: BmSpace.lg, vertical: compact ? BmSpace.lg : BmSpace.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 30, color: theme.colorScheme.onPrimaryContainer),
            ),
            const SizedBox(height: BmSpace.md),
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            if (message != null) ...[
              const SizedBox(height: BmSpace.xs),
              Text(message!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
            if (action != null) ...[const SizedBox(height: BmSpace.md), action!],
          ]),
        ),
      ),
    );
  }
}

/// Error message with a retry action.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry, this.title = 'Something went wrong'});
  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.cloud_off_outlined,
    title: title,
    message: message,
    action: onRetry == null
        ? null
        : OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
  );
}

/// Inline notice for errors or information at the top of a section.
class InlineNotice extends StatelessWidget {
  const InlineNotice({super.key, required this.message, this.tone = BmTone.info, this.icon, this.action});
  final String message;
  final BmTone tone;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = _toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.all(BmSpace.sm + 2),
      decoration: BoxDecoration(color: colors.background, borderRadius: BmRadius.control),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon ?? switch (tone) {
          BmTone.error => Icons.error_outline,
          BmTone.warning => Icons.warning_amber_rounded,
          BmTone.success => Icons.check_circle_outline,
          _ => Icons.info_outline,
        }, color: colors.foreground, size: 20),
        const SizedBox(width: BmSpace.sm),
        Expanded(child: Text(message, style: TextStyle(color: colors.foreground, height: 1.45))),
        if (action != null) ...[const SizedBox(width: BmSpace.xs), action!],
      ]),
    );
  }
}

/// Pulsing placeholder block for skeleton loading.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, required this.height, this.radius = BmRadius.sm});
  final double? width;
  final double height;
  final double radius;
  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return FadeTransition(
      opacity: Tween(begin: .45, end: 1.0).animate(_controller),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(widget.radius)),
      ),
    );
  }
}

/// Skeleton for a grid of listing cards while results load.
class ListingGridSkeleton extends StatelessWidget {
  const ListingGridSkeleton({super.key, this.count = 3});
  final int count;

  @override
  Widget build(BuildContext context) => ResponsiveGrid(
    minItemWidth: 280,
    children: [
      for (var i = 0; i < count; i++)
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            AspectRatio(aspectRatio: 16 / 10, child: SkeletonBox(height: double.infinity, radius: 0)),
            Padding(
              padding: EdgeInsets.all(BmSpace.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SkeletonBox(width: 180, height: 18),
                SizedBox(height: 10),
                SkeletonBox(width: 120, height: 14),
                SizedBox(height: 10),
                SkeletonBox(width: 90, height: 22),
              ]),
            ),
          ]),
        ),
    ],
  );
}

/// Lays children out in equal-width columns sized to the available width.
class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minItemWidth = 280,
    this.maxColumns = 4,
    this.spacing = BmSpace.md,
  });
  final List<Widget> children;
  final double minItemWidth;
  final int maxColumns;
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final width = constraints.maxWidth;
    final columns = ((width + spacing) / (minItemWidth + spacing)).floor().clamp(1, maxColumns);
    final itemWidth = (width - (columns - 1) * spacing) / columns;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [for (final child in children) SizedBox(width: itemWidth, child: child)],
    );
  });
}

/// Consistent confirmation dialog; returns true when the user confirms.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError) : null,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Constrains page content to a comfortable reading width with responsive padding.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1280, this.controller, this.onRefresh});
  final List<Widget> children;
  final double maxWidth;
  final ScrollController? controller;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final pad = BmSpace.page(width);
    final list = ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(pad, pad, pad, BmSpace.xl),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

/// Plain-language account type for the signed-in user.
String accountTypeLabel(String? role) => switch (role) {
  'owner' => 'Property owner',
  'admin' => 'Administrator',
  'renter' => 'Renter',
  _ => 'Account',
};

/// Join date of the signed-in user, or "—" when unknown.
String memberSinceLabel() {
  final raw = BoardMapApi.instance.user?['created_at'] as String?;
  return formatShortDate(raw == null ? null : DateTime.tryParse(raw)?.toLocal());
}
