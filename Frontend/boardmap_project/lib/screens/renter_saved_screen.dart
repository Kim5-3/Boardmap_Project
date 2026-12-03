import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import '../widgets/listing_card.dart';
import '../widgets/ui.dart';

class RenterSavedScreen extends StatefulWidget {
  const RenterSavedScreen({
    super.key,
    required this.houses,
    required this.savedNames,
    required this.onToggleSaved,
    required this.onSelect,
  });
  final List<BoardingHouse> houses;
  final Set<String> savedNames;
  final ValueChanged<String> onToggleSaved;
  final ValueChanged<BoardingHouse> onSelect;

  @override
  State<RenterSavedScreen> createState() => _RenterSavedScreenState();
}

class _RenterSavedScreenState extends State<RenterSavedScreen> {
  String _sort = 'Name: A to Z';

  @override
  Widget build(BuildContext context) {
    final saved = widget.houses
        .where((house) => widget.savedNames.contains(boardingHouseFavoriteKey(house)))
        .toList();
    if (_sort == 'Price: Low to High') {
      saved.sort((a, b) => (a.minPrice ?? a.price).compareTo(b.minPrice ?? b.price));
    }
    if (_sort == 'Name: A to Z') {
      saved.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return PageBody(children: [
      PageHeader(
        title: 'Saved',
        subtitle: 'Boarding houses you are considering. Saved places stay here when you sign in again.',
        actions: [
          if (saved.isNotEmpty)
            DropdownButton<String>(
              value: _sort,
              underline: const SizedBox.shrink(),
              borderRadius: BmRadius.control,
              items: const [
                DropdownMenuItem(value: 'Name: A to Z', child: Text('Name: A to Z')),
                DropdownMenuItem(value: 'Price: Low to High', child: Text('Price: low to high')),
              ],
              onChanged: (value) => setState(() => _sort = value ?? _sort),
            ),
        ],
      ),
      const SizedBox(height: BmSpace.lg),
      if (saved.isEmpty)
        const SurfaceCard(
          child: EmptyState(
            icon: Icons.favorite_border,
            title: 'Nothing saved yet',
            message: 'Tap the heart on any boarding house to keep it here while you compare.',
          ),
        )
      else
        ResponsiveGrid(minItemWidth: 290, children: [
          for (final house in saved)
            ListingCard(
              house: house,
              saved: true,
              onSave: () => widget.onToggleSaved(boardingHouseFavoriteKey(house)),
              onView: () => widget.onSelect(house),
            ),
        ]),
    ]);
  }
}
