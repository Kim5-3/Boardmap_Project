import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import '../widgets/listing_card.dart';
import '../widgets/ui.dart';

class RenterRecommendationsScreen extends StatefulWidget {
  const RenterRecommendationsScreen({
    super.key,
    required this.houses,
    required this.onSelect,
    required this.onEditPreferences,
  });
  final List<BoardingHouse> houses;
  final ValueChanged<BoardingHouse> onSelect;
  final VoidCallback onEditPreferences;

  @override
  State<RenterRecommendationsScreen> createState() =>
      _RenterRecommendationsScreenState();
}

class _RenterRecommendationsScreenState
    extends State<RenterRecommendationsScreen> {
  String _sort = 'Best match';
  final Set<String> _compared = {};

  @override
  Widget build(BuildContext context) {
    final houses = [...widget.houses];
    if (_sort != 'Best match') {
      houses.sort((a, b) {
        final fullSort = (a.availableRooms == 0 ? 1 : 0)
            .compareTo(b.availableRooms == 0 ? 1 : 0);
        if (fullSort != 0) return fullSort;
        return switch (_sort) {
          'Price: Low to High' => a.price.compareTo(b.price),
          'Price: High to Low' => b.price.compareTo(a.price),
          'Availability' => b.availableRooms.compareTo(a.availableRooms),
          _ => 0,
        };
      });
    }
    return PageBody(children: [
      PageHeader(
        title: 'Recommended for you',
        subtitle: 'Ranked by our matching model using your search preferences and real listing details. Places with vacancies come first.',
        actions: [
          DropdownButton<String>(
            value: _sort,
            underline: const SizedBox.shrink(),
            borderRadius: BmRadius.control,
            items: const [
              DropdownMenuItem(value: 'Best match', child: Text('Best match')),
              DropdownMenuItem(value: 'Price: Low to High', child: Text('Price: low to high')),
              DropdownMenuItem(value: 'Price: High to Low', child: Text('Price: high to low')),
              DropdownMenuItem(value: 'Availability', child: Text('Most rooms available')),
            ],
            onChanged: (value) => setState(() => _sort = value ?? _sort),
          ),
          OutlinedButton.icon(onPressed: widget.onEditPreferences, icon: const Icon(Icons.tune), label: const Text('Change preferences')),
        ],
      ),
      const SizedBox(height: BmSpace.lg),
      if (_compared.isNotEmpty) ...[
        _CompareBar(count: _compared.length, onClear: () => setState(_compared.clear), onCompare: _showComparison),
        const SizedBox(height: BmSpace.md),
      ],
      if (houses.isEmpty)
        SurfaceCard(
          child: EmptyState(
            icon: Icons.auto_awesome_outlined,
            title: 'No recommendations yet',
            message: 'Set a budget, room type, or amenities on the Home page, then choose "Find my best matches".',
            action: FilledButton(onPressed: widget.onEditPreferences, child: const Text('Set preferences')),
          ),
        )
      else
        ResponsiveGrid(minItemWidth: 290, children: [
          for (final house in houses) _recommendation(context, house),
        ]),
    ]);
  }

  Widget _recommendation(BuildContext context, BoardingHouse house) {
    final theme = Theme.of(context);
    final key = boardingHouseFavoriteKey(house);
    final reasons = house.matchReasons.where((r) => !r.startsWith('Ranked by')).take(3).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListingCard(house: house, onView: () => widget.onSelect(house)),
      if (reasons.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(BmSpace.xs, BmSpace.xs, BmSpace.xs, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final reason in reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.check, size: 16, color: theme.colorScheme.secondary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(reason, style: theme.textTheme.bodySmall)),
                ]),
              ),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          label: const Text('Compare'),
          selected: _compared.contains(key),
          onSelected: (value) => setState(() {
            if (value && _compared.length < 3) _compared.add(key);
            if (!value) _compared.remove(key);
          }),
        ),
      ),
    ]);
  }

  Future<void> _showComparison() async {
    final selected = widget.houses
        .where((house) => _compared.contains(boardingHouseFavoriteKey(house)))
        .toList();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Compare boarding houses'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: selected
                  .map(
                    (house) => ListTile(
                      title: Text(house.name),
                      subtitle: Text(
                        '${house.location}\n${house.availableRooms} rooms available · ${house.roomType}\nAmenities: ${house.amenities.isEmpty ? 'Not provided' : house.amenities.join(', ')}',
                      ),
                      trailing: Text('${house.priceLabel}/mo'),
                      isThreeLine: true,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _CompareBar extends StatelessWidget {
  const _CompareBar({
    required this.count,
    required this.onClear,
    required this.onCompare,
  });
  final int count;
  final VoidCallback onClear;
  final VoidCallback onCompare;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '$count of 3 places selected',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSecondaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        TextButton(onPressed: onClear, child: const Text('Clear')),
        FilledButton.tonal(onPressed: onCompare, child: const Text('Compare')),
      ],
    ),
  );
}

