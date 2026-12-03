import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/boarding_house.dart';
import '../models/listing_options.dart';
import '../design/tokens.dart';
import '../services/api_service.dart';
import 'boarding_house_image.dart';
import 'listing_card.dart' show amenityIcon;
import 'map_layers.dart';
import 'ui.dart';

String _peso(double? value) => value == null ? '—' : '₱${formatPeso(value)}';

/// Full listing information as renters see it.
class ListingDetailsView extends StatelessWidget {
  const ListingDetailsView({
    super.key,
    required this.house,
    this.showStatus = false,
    this.header,
    this.showGallery = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });
  final BoardingHouse house;
  final bool showStatus;
  final Widget? header;
  final bool showGallery;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final address = [house.location, if (house.barangay.isNotEmpty && !house.location.contains(house.barangay)) 'Brgy. ${house.barangay}']
        .join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ?header,
        if (showGallery) ListingPhotoGallery(house: house),
        Padding(
          padding: padding.copyWith(top: 16, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 8, runSpacing: 6, children: [
                _pill(context, house.propertyType, Icons.home_work_outlined),
                if (house.genderPolicy.isNotEmpty) _pill(context, house.genderPolicy, Icons.wc_outlined),
                if (showStatus) StatusBadge.listing(house.status),
                if (showStatus && house.hasPendingChanges)
                  const StatusBadge(label: 'Changes pending review', tone: BmTone.warning, icon: Icons.edit_note),
              ]),
              const SizedBox(height: 10),
              Semantics(header: true, child: Text(house.name, style: theme.textTheme.headlineSmall)),
              const SizedBox(height: 4),
              Row(children: [
                Icon(Icons.place_outlined, size: 18, color: colors.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(child: Text(address, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 15))),
              ]),
              if (house.landmark.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 22, top: 2),
                  child: Text('Near ${house.landmark}', style: TextStyle(color: colors.onSurfaceVariant)),
                ),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 8, children: [
                _stat(context, house.priceLabel, 'per month'),
                _stat(context, house.availabilityLabel, house.isFull ? 'no vacancy now' : 'right now', warn: house.isFull),
                if (house.distanceKm != null) _stat(context, '${house.distanceKm!.toStringAsFixed(1)} km', 'straight-line from you'),
              ]),
              const SizedBox(height: 10),
              _trustLine(context),
            ],
          ),
        ),
        if (house.description.trim().isNotEmpty) _section(context, 'About this place', Text(house.description, style: const TextStyle(height: 1.5))),
        _section(context, 'Rooms and prices', _roomsTable(context)),
        _section(context, 'Price breakdown', _priceBreakdown(context)),
        for (final category in const ['bathroom', 'amenity', 'utility', 'safety'])
          if (house.featuresIn(category).isNotEmpty)
            _section(context, featureCategoryInfo[category]!.$1, _featureWrap(context, house.featuresIn(category))),
        if (house.features.isEmpty && house.amenities.isNotEmpty)
          _section(context, 'Amenities', _featureWrap(context, [for (final a in house.amenities) ListingFeature(value: a)])),
        if (house.featuresIn('rule').isNotEmpty || house.rules.trim().isNotEmpty || house.curfewDetails.trim().isNotEmpty)
          _section(context, 'House rules', Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (house.featuresIn('rule').isNotEmpty) _featureWrap(context, house.featuresIn('rule')),
              if (house.curfewDetails.trim().isNotEmpty && house.featuresIn('rule').every((f) => f.value != 'Curfew'))
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('Curfew: ${house.curfewDetails}')),
              if (house.rules.trim().isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text(house.rules, style: const TextStyle(height: 1.5))),
            ],
          )),
        if (house.featuresIn('accessibility').isNotEmpty)
          _section(context, 'Nearby places', Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _featureWrap(context, house.featuresIn('accessibility')),
              const SizedBox(height: 6),
              Text('Reported by the owner. Check distances on the map.', style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
            ],
          )),
        _section(context, 'Location', _locationBlock(context, address)),
        _section(context, 'Contact', _contactBlock(context)),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _trustLine(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final parts = <String>[
      if (house.updatedAt != null) 'Last updated ${formatShortDate(house.updatedAt)}',
      if (house.availabilityConfirmedAt != null) 'Availability confirmed ${formatShortDate(house.availabilityConfirmedAt)}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.fact_check_outlined, size: 18, color: colors.primary),
        const SizedBox(width: 6),
        Expanded(child: Text(parts.join(' · '), style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant))),
      ],
    );
  }

  Widget _pill(BuildContext context, String text, IconData icon) =>
      StatusBadge(label: text, tone: BmTone.primary, icon: icon);

  Widget _stat(BuildContext context, String value, String label, {bool warn = false}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: warn ? colors.errorContainer : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: warn ? colors.onErrorContainer : colors.onSurface)),
        Text(label, style: TextStyle(fontSize: 12, color: warn ? colors.onErrorContainer : colors.onSurfaceVariant)),
      ]),
    );
  }

  Widget _section(BuildContext context, String title, Widget child) => Padding(
    padding: padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: BmSpace.sm),
        child,
      ],
    ),
  );

  Widget _featureWrap(BuildContext context, List<ListingFeature> features) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final feature in features)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(BmRadius.sm),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(amenityIcon(feature.value), size: 18, color: colors.secondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                [feature.value, if (feature.details.trim().isNotEmpty) feature.details.trim(), if (feature.amount != null) _peso(feature.amount)].join(' · '),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _roomsTable(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (house.rooms.isEmpty) {
      return Text('${house.roomType} · ₱${formatPeso(house.price)}/month · ${house.availabilityLabel}');
    }
    return Column(children: [
      for (final room in house.rooms)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(room.roomType, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (room.maxOccupants != null) 'Up to ${room.maxOccupants} ${room.maxOccupants == 1 ? 'person' : 'people'}',
                      if (room.bedArrangement.isNotEmpty) room.bedArrangement,
                      if (room.bathroomArrangement.isNotEmpty) room.bathroomArrangement,
                    ].join(' · '),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(room.monthlyPrice == null ? 'Ask owner' : '${_peso(room.monthlyPrice)}/mo',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: colors.primary)),
                const SizedBox(height: 4),
                _availabilityChip(context, room),
              ]),
            ],
          ),
        ),
    ]);
  }

  Widget _availabilityChip(BuildContext context, RoomOption room) {
    final colors = Theme.of(context).colorScheme;
    final open = room.isOpen;
    final text = !open
        ? (room.availabilityStatus == 'Not Available' ? 'Not available' : 'Full')
        : '${room.availableUnits}${room.totalUnits != null ? ' of ${room.totalUnits}' : ''} ${room.unitLabel}${room.availableUnits == 1 ? '' : 's'} free';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: open ? colors.primaryContainer : colors.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: open ? colors.onPrimaryContainer : colors.onErrorContainer)),
    );
  }

  Widget _priceBreakdown(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = <(String, String)>[
      ('Monthly rent', house.priceLabel),
      if (house.weeklyRent != null) ('Weekly rate', _peso(house.weeklyRent)),
      if (house.dailyRent != null) ('Daily rate', _peso(house.dailyRent)),
      if (house.securityDeposit != null) ('Security deposit', _peso(house.securityDeposit)),
      if (house.advancePayment != null) ('Advance payment', _peso(house.advancePayment)),
      for (final utility in house.featuresIn('utility'))
        if (utility.amount != null || utility.details.isNotEmpty)
          (utility.value, [if (utility.amount != null) _peso(utility.amount), if (utility.details.isNotEmpty) utility.details].join(' · ')),
    ];
    final firstMonth = house.minPrice ?? house.price.toDouble();
    final moveIn = firstMonth + (house.securityDeposit ?? 0) + (house.advancePayment ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text(row.$1)),
              Flexible(child: Text(row.$2, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        if (house.securityDeposit != null || house.advancePayment != null) ...[
          const Divider(),
          Row(children: [
            const Expanded(child: Text('Estimated move-in cost', style: TextStyle(fontWeight: FontWeight.w800))),
            Text(_peso(moveIn), style: TextStyle(fontWeight: FontWeight.w900, color: colors.primary)),
          ]),
          Text('First month at the lowest listed rate plus deposit and advance. Utilities are extra unless listed as included.',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
        ],
        if (house.depositTerms.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Payment terms: ${house.depositTerms}')),
        if (house.otherCharges.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Other charges: ${house.otherCharges}')),
      ],
    );
  }

  Widget _locationBlock(BuildContext context, String address) {
    final colors = Theme.of(context).colorScheme;
    if (!house.hasCoordinates) {
      return Text('The owner has not pinned this listing on the map yet. Address: $address', style: TextStyle(color: colors.onSurfaceVariant));
    }
    final point = LatLng(house.latitude!, house.longitude!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 190,
            child: FlutterMap(
              options: MapOptions(initialCenter: point, initialZoom: 17, interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.scrollWheelZoom)),
              children: [
                ...boardMapTileLayers(MapLayerKind.hybrid),
                MarkerLayer(markers: [
                  Marker(point: point, width: 44, height: 44, alignment: Alignment.topCenter, child: Icon(Icons.location_pin, color: colors.error, size: 44)),
                ]),
                boardMapAttribution(MapLayerKind.hybrid),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText('${house.latitude!.toStringAsFixed(6)}, ${house.longitude!.toStringAsFixed(6)}', style: TextStyle(color: colors.onSurfaceVariant)),
      ],
    );
  }

  Widget _contactBlock(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = <(IconData, String)>[
      if (house.contactPerson.isNotEmpty) (Icons.person_outline, house.contactPerson),
      if (house.contactNumber.isNotEmpty) (Icons.phone_outlined, house.contactNumber),
      if (house.contactEmail.isNotEmpty) (Icons.email_outlined, house.contactEmail),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [Icon(row.$1, size: 18, color: colors.primary), const SizedBox(width: 8), SelectableText(row.$2)]),
          ),
        Text(
          rows.isEmpty
              ? 'Send an inquiry through BoardMap to reach the owner.'
              : 'You can also send an inquiry through BoardMap so the conversation is saved.',
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Swipeable photo gallery with thumbnails.
class ListingPhotoGallery extends StatefulWidget {
  const ListingPhotoGallery({super.key, required this.house, this.height = 260});
  final BoardingHouse house;
  final double height;
  @override
  State<ListingPhotoGallery> createState() => _ListingPhotoGalleryState();
}

class _ListingPhotoGalleryState extends State<ListingPhotoGallery> {
  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int index) => _pages.animateToPage(index, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final urls = widget.house.imageUrls;
    if (urls.isEmpty) {
      return SizedBox(height: widget.height * .6, width: double.infinity, child: const ListingImagePlaceholder(label: 'No photos yet'));
    }
    return SizedBox(
      height: widget.height,
      child: Stack(children: [
        PageView.builder(
          controller: _pages,
          itemCount: urls.length,
          onPageChanged: (index) => setState(() => _index = index),
          itemBuilder: (_, index) => Image.network(
            BoardMapApi.urlFor(urls[index]).toString(),
            fit: BoxFit.cover,
            width: double.infinity,
            errorBuilder: (_, _, _) => const ListingImagePlaceholder(label: 'This photo could not be loaded'),
          ),
        ),
        if (urls.length > 1) ...[
          Positioned(left: 8, top: 0, bottom: 0, child: Center(child: IconButton.filledTonal(
            tooltip: 'Previous photo', onPressed: _index == 0 ? null : () => _go(_index - 1), icon: const Icon(Icons.chevron_left)))),
          Positioned(right: 8, top: 0, bottom: 0, child: Center(child: IconButton.filledTonal(
            tooltip: 'Next photo', onPressed: _index == urls.length - 1 ? null : () => _go(_index + 1), icon: const Icon(Icons.chevron_right)))),
          Positioned(
            right: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
              child: Text('${_index + 1} / ${urls.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Opens the full listing page with the renter's actions.
Future<void> showListingDetails(
  BuildContext context,
  BoardingHouse house, {
  bool saved = false,
  VoidCallback? onToggleSaved,
  void Function(int inquiryId)? onOpenInquiry,
}) => Navigator.of(context).push(MaterialPageRoute<void>(
  builder: (_) => ListingDetailsScreen(
    house: house,
    saved: saved,
    onToggleSaved: onToggleSaved,
    onOpenInquiry: onOpenInquiry,
  ),
));

/// Property details page.
///
/// Desktop: two columns; the summary panel (price, availability, inquiry) stays in view
/// while the details scroll. Phone: one column with the price and inquiry button pinned
/// to the bottom.
class ListingDetailsScreen extends StatefulWidget {
  const ListingDetailsScreen({super.key, required this.house, this.saved = false, this.onToggleSaved, this.onOpenInquiry});
  final BoardingHouse house;
  final bool saved;
  final VoidCallback? onToggleSaved;
  final void Function(int inquiryId)? onOpenInquiry;

  @override
  State<ListingDetailsScreen> createState() => _ListingDetailsScreenState();
}

class _ListingDetailsScreenState extends State<ListingDetailsScreen> {
  late bool _saved = widget.saved;

  BoardingHouse get house => widget.house;
  bool get _renter => BoardMapApi.instance.user?['role'] == 'renter';

  void _toggleSaved() {
    widget.onToggleSaved?.call();
    setState(() => _saved = !_saved);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_saved ? 'Saved to your list.' : 'Removed from saved.')));
  }

  Future<void> _inquire() => composeInquiry(context, house, onOpenInquiry: widget.onOpenInquiry);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return Scaffold(
      appBar: AppBar(
        title: Text(house.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.onToggleSaved != null)
            IconButton(
              tooltip: _saved ? 'Remove from saved' : 'Save listing',
              onPressed: _toggleSaved,
              icon: Icon(_saved ? Icons.favorite : Icons.favorite_border, color: _saved ? BmColors.error : null),
            ),
          if (_renter)
            IconButton(tooltip: 'Report this listing', onPressed: () => reportListing(context, house), icon: const Icon(Icons.flag_outlined)),
          const SizedBox(width: BmSpace.xs),
        ],
      ),
      body: wide ? _wide(context) : SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.only(bottom: BmSpace.lg),
              child: ListingDetailsView(house: house),
            ),
          ),
        ),
      ),
      bottomNavigationBar: wide ? null : _phoneActionBar(context),
    );
  }

  Widget _wide(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1240),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(BmSpace.xl, BmSpace.lg, BmSpace.lg, BmSpace.xl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ClipRRect(borderRadius: BmRadius.card, child: ListingPhotoGallery(house: house, height: 420)),
              ListingDetailsView(house: house, showGallery: false, padding: EdgeInsets.zero),
            ]),
          ),
        ),
        SizedBox(
          width: 380,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(0, BmSpace.lg, BmSpace.xl, BmSpace.xl),
            child: _summaryCard(context),
          ),
        ),
      ]),
    ),
  );

  Widget _summaryCard(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
        Text(value, style: theme.textTheme.titleSmall),
      ]),
    );
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: house.priceLabel, style: theme.textTheme.headlineSmall?.copyWith(color: theme.colorScheme.primary)),
          TextSpan(text: ' / month', style: theme.textTheme.bodyMedium),
        ])),
        const SizedBox(height: BmSpace.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: house.isFull
              ? const StatusBadge(label: 'Currently full', tone: BmTone.error, icon: Icons.do_not_disturb_on_outlined)
              : StatusBadge(label: house.availabilityLabel, tone: BmTone.success, icon: Icons.event_available_outlined),
        ),
        const SizedBox(height: BmSpace.md),
        row('Room types', '${house.displayRoomTypes.length}'),
        if (house.securityDeposit != null) row('Security deposit', _peso(house.securityDeposit)),
        if (house.advancePayment != null) row('Advance payment', _peso(house.advancePayment)),
        if (house.genderPolicy.isNotEmpty) row('Who can stay', house.genderPolicy),
        const SizedBox(height: BmSpace.md),
        if (_renter)
          FilledButton.icon(
            onPressed: house.isFull ? null : _inquire,
            icon: const Icon(Icons.chat_bubble_outline),
            label: Text(house.isFull ? 'Currently full' : 'Send inquiry'),
          ),
        if (widget.onToggleSaved != null) ...[
          const SizedBox(height: BmSpace.xs),
          OutlinedButton.icon(
            onPressed: _toggleSaved,
            icon: Icon(_saved ? Icons.favorite : Icons.favorite_border),
            label: Text(_saved ? 'Saved' : 'Save for later'),
          ),
        ],
        if (house.contactNumber.isNotEmpty || house.contactPerson.isNotEmpty) ...[
          const Divider(height: 32),
          Text('Contact', style: theme.textTheme.titleSmall),
          const SizedBox(height: BmSpace.xs),
          if (house.contactPerson.isNotEmpty) Text(house.contactPerson),
          if (house.contactNumber.isNotEmpty) SelectableText(house.contactNumber, style: theme.textTheme.titleSmall),
        ],
        if (_renter) ...[
          const SizedBox(height: BmSpace.sm),
          TextButton.icon(
            onPressed: () => reportListing(context, house),
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text('Report a problem with this listing'),
          ),
        ],
      ]),
    );
  }

  Widget _phoneActionBar(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.sm, BmSpace.md, BmSpace.sm),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(house.priceLabel, style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
                Text(house.isFull ? 'Currently full' : '${house.availabilityLabel} · per month',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
              ]),
            ),
            if (_renter)
              FilledButton.icon(
                onPressed: house.isFull ? null : _inquire,
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(house.isFull ? 'Full' : 'Send inquiry'),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Asks the owner about a specific room type. Returns true when sent.
Future<bool> composeInquiry(
  BuildContext context,
  BoardingHouse house, {
  void Function(int inquiryId)? onOpenInquiry,
}) async {
  final openRooms = house.rooms.where((room) => room.isOpen).toList();
  final message = TextEditingController();
  int? roomId = openRooms.length == 1 ? openRooms.first.id : null;
  String? error;
  var sending = false;
  final sent = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text('Ask about ${house.name}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (openRooms.isNotEmpty) ...[
                  DropdownButtonFormField<int?>(
                    initialValue: roomId,
                    decoration: const InputDecoration(labelText: 'Room type you are interested in', border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Not sure yet / any room')),
                      for (final room in openRooms)
                        DropdownMenuItem<int?>(
                          value: room.id,
                          child: Text('${room.roomType}${room.monthlyPrice == null ? '' : ' · ₱${formatPeso(room.monthlyPrice!)}/mo'}'),
                        ),
                    ],
                    onChanged: (value) => setDialogState(() => roomId = value),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final template in const [
                    'Is this still available?',
                    'Can I visit this week?',
                    'What is included in the monthly rent?',
                    'How much is the deposit and advance?',
                  ])
                    ActionChip(
                      label: Text(template),
                      onPressed: () => setDialogState(() {
                        message.text = message.text.trim().isEmpty ? template : '${message.text.trim()} $template';
                      }),
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: message,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Your message',
                    hintText: 'Ask about availability, rent, or a visit.',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) Text(error!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: sending ? null : () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: sending
                ? null
                : () async {
                    final text = message.text.trim();
                    if (text.isEmpty) {
                      setDialogState(() => error = 'Write a message before sending.');
                      return;
                    }
                    setDialogState(() {
                      sending = true;
                      error = null;
                    });
                    try {
                      await BoardMapApi.instance.sendInquiry(house.id!, text, roomId: roomId);
                      if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                    } on ApiException catch (e) {
                      final existing = (e.data?['inquiry_id'] as num?)?.toInt();
                      if (existing != null && onOpenInquiry != null && dialogContext.mounted) {
                        Navigator.pop(dialogContext, false);
                        onOpenInquiry(existing);
                        return;
                      }
                      setDialogState(() {
                        sending = false;
                        error = e.message;
                      });
                    }
                  },
            child: Text(sending ? 'Sending…' : 'Send'),
          ),
        ],
      ),
    ),
  );
  message.dispose();
  if (sent == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Inquiry sent. You can follow the conversation in My Inquiries.')),
    );
  }
  return sent == true;
}

/// Lets a renter report an inaccurate or suspicious listing to administrators.
Future<void> reportListing(BuildContext context, BoardingHouse house) async {
  const reasons = {
    'Incorrect Property Information': 'Wrong price, rooms, photos, or details',
    'Map and Location Problems': 'The map pin or address is wrong',
    'Boarding House Listing Issues': 'Suspicious, fake, or duplicate listing',
  };
  var category = reasons.keys.first;
  final details = TextEditingController();
  String? error;
  final submitted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text('Report "${house.name}"'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<String>(
                groupValue: category,
                onChanged: (value) => setDialogState(() => category = value ?? category),
                child: Column(children: [
                  for (final entry in reasons.entries)
                    RadioListTile<String>(value: entry.key, title: Text(entry.value), contentPadding: EdgeInsets.zero),
                ]),
              ),
              TextField(
                controller: details,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'What is wrong?', border: OutlineInputBorder()),
              ),
              if (error != null) Text(error!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (details.text.trim().length < 10) {
                setDialogState(() => error = 'Please describe the problem in a sentence or two.');
                return;
              }
              final subject = '${reasons[category]}: ${house.name}';
              try {
                await BoardMapApi.instance.submitIssueReport(
                  category: category,
                  subject: subject.length > 100 ? subject.substring(0, 100) : subject,
                  description: details.text.trim(),
                  boardingHouseId: house.id,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } on ApiException catch (e) {
                setDialogState(() => error = e.message);
              }
            },
            child: const Text('Send report'),
          ),
        ],
      ),
    ),
  );
  details.dispose();
  if (submitted == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Thank you. An administrator will review this listing.')),
    );
  }
}
