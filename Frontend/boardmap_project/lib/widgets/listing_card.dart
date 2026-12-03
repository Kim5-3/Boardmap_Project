import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import 'boarding_house_image.dart';
import 'ui.dart';

IconData amenityIcon(String value) {
  final v = value.toLowerCase();
  if (v.contains('wi-fi') || v.contains('wifi') || v.contains('internet')) return Icons.wifi;
  if (v.contains('air')) return Icons.ac_unit;
  if (v.contains('fan')) return Icons.mode_fan_off_outlined;
  if (v.contains('bath') || v.contains('toilet') || v.contains('shower') || v.contains('cr')) return Icons.shower_outlined;
  if (v.contains('kitchen') || v.contains('cooking')) return Icons.soup_kitchen_outlined;
  if (v.contains('laundry') || v.contains('washing')) return Icons.local_laundry_service_outlined;
  if (v.contains('parking')) return Icons.local_parking;
  if (v.contains('cctv') || v.contains('security') || v.contains('guard')) return Icons.videocam_outlined;
  if (v.contains('study') || v.contains('table')) return Icons.desk_outlined;
  if (v.contains('water')) return Icons.water_drop_outlined;
  if (v.contains('bed') || v.contains('mattress')) return Icons.bed_outlined;
  return Icons.check_circle_outline;
}

/// Listing summary card used across renter screens.
///
/// The default layout puts a 16:10 photo above a fixed text structure so cards in a grid
/// line up. [compact] puts the photo beside the text for narrow side panels and sheets.
class ListingCard extends StatefulWidget {
  const ListingCard({
    super.key,
    required this.house,
    required this.onView,
    this.saved = false,
    this.onSave,
    this.selected = false,
    this.compact = false,
    this.distanceLabel,
    this.onTap,
  });

  final BoardingHouse house;
  final VoidCallback onView;
  final VoidCallback? onSave;
  final VoidCallback? onTap;
  final bool saved;
  final bool selected;
  final bool compact;
  final String? distanceLabel;

  @override
  State<ListingCard> createState() => _ListingCardState();
}

class _ListingCardState extends State<ListingCard> {
  bool _hover = false;

  BoardingHouse get house => widget.house;

  String? get _distance =>
      widget.distanceLabel ?? (house.distanceKm == null ? null : '${house.distanceKm!.toStringAsFixed(1)} km away');

  List<String> get _highlights => [
    ...house.featuresIn('amenity').map((f) => f.value),
    ...house.featuresIn('bathroom').map((f) => f.value),
    if (house.features.isEmpty) ...house.amenities,
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = BorderSide(color: widget.selected ? scheme.primary : scheme.outlineVariant, width: widget.selected ? 2 : 1);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _hover && !widget.compact ? -2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BmRadius.card,
          boxShadow: [
            if (_hover && !widget.compact)
              BoxShadow(color: scheme.shadow.withValues(alpha: .10), blurRadius: 18, offset: const Offset(0, 8)),
          ],
        ),
        child: Material(
          color: scheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BmRadius.card, side: border),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap ?? widget.onView,
            child: Semantics(
              button: true,
              label: '${house.name}, ${house.priceLabel} per month, ${house.availabilityLabel}',
              child: widget.compact ? _compact(context) : _tall(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _availabilityBadge() => house.isFull
      ? const StatusBadge(label: 'Full', tone: BmTone.error, icon: Icons.do_not_disturb_on_outlined, dense: true)
      : StatusBadge(label: house.availabilityLabel, tone: BmTone.success, icon: Icons.event_available_outlined, dense: true);

  Widget _saveButton(ColorScheme scheme) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: Color(0x29101828), blurRadius: 6, offset: Offset(0, 1))],
    ),
    child: IconButton(
      tooltip: widget.saved ? 'Remove from saved' : 'Save listing',
      onPressed: widget.onSave,
      icon: Icon(widget.saved ? Icons.favorite : Icons.favorite_border, color: widget.saved ? BmColors.error : BmColors.primary),
    ),
  );

  // One line that scales down rather than wrapping, so card heights stay predictable.
  Widget _price(ThemeData theme) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text.rich(
      TextSpan(children: [
        TextSpan(text: house.priceLabel, style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
        TextSpan(text: ' /month', style: theme.textTheme.bodySmall),
      ]),
      maxLines: 1,
    ),
  );

  Widget _line(ThemeData theme, IconData icon, String text) => Row(children: [
    Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
    const SizedBox(width: 6),
    Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall)),
  ]);

  Widget _tall(BuildContext context) {
    final theme = Theme.of(context);
    final highlights = _highlights;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 16 / 10,
        child: Stack(fit: StackFit.expand, children: [
          BoardingHouseImage(house: house, width: double.infinity, height: double.infinity),
          Positioned(left: 10, top: 10, right: 60, child: Align(alignment: Alignment.centerLeft, child: _availabilityBadge())),
          if (widget.onSave != null) Positioned(right: 8, top: 6, child: _saveButton(theme.colorScheme)),
          if (_distance != null)
            Positioned(
              right: 10,
              bottom: 10,
              child: StatusBadge(label: _distance!, tone: BmTone.neutral, icon: Icons.near_me_outlined, dense: true),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.sm + 2, BmSpace.md, BmSpace.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Fixed two-line title area keeps cards in a row the same height.
          SizedBox(
            height: 44,
            child: Text(house.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(height: 1.35)),
          ),
          const SizedBox(height: 4),
          _line(theme, Icons.place_outlined, house.barangay.isNotEmpty ? 'Brgy. ${house.barangay}, Cabadbaran City' : house.location),
          const SizedBox(height: 4),
          _line(theme, Icons.bed_outlined, '${house.displayRoomTypes.join(', ')} · ${house.propertyType}'),
          const SizedBox(height: BmSpace.sm),
          SizedBox(
            height: 26,
            child: highlights.isEmpty
                ? Text('Amenities not listed', style: theme.textTheme.bodySmall)
                // Each amenity is Flexible so the row shrinks (with ellipsis) to fit narrow cards
                // instead of overflowing.
                : Row(children: [
                    for (final value in highlights.take(3))
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Tooltip(
                            message: value,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(amenityIcon(value), size: 16, color: theme.colorScheme.secondary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 74),
                                  child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    if (highlights.length > 3) Text('+${highlights.length - 3}', style: theme.textTheme.labelSmall),
                  ]),
          ),
        ]),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.xs, BmSpace.xs, BmSpace.xs),
        child: Row(children: [
          Expanded(child: _price(theme)),
          TextButton(onPressed: widget.onView, child: const Text('View details')),
        ]),
      ),
    ]);
  }

  Widget _compact(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(BmSpace.sm),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        BoardingHouseImage(house: house, width: 104, height: 104, borderRadius: BorderRadius.circular(BmRadius.md)),
        const SizedBox(width: BmSpace.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(house.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontSize: 15))),
              if (widget.onSave != null)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: widget.saved ? 'Remove from saved' : 'Save listing',
                    onPressed: widget.onSave,
                    icon: Icon(widget.saved ? Icons.favorite : Icons.favorite_border, size: 20,
                        color: widget.saved ? BmColors.error : theme.colorScheme.primary),
                  ),
                ),
            ]),
            const SizedBox(height: 2),
            _price(theme),
            const SizedBox(height: 4),
            _availabilityBadge(),
            const SizedBox(height: 6),
            _line(theme, Icons.place_outlined, house.barangay.isNotEmpty ? 'Brgy. ${house.barangay}' : house.location),
            if (_distance != null) ...[
              const SizedBox(height: 2),
              _line(theme, Icons.near_me_outlined, _distance!),
            ],
          ]),
        ),
      ]),
    );
  }
}
