import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/boarding_house.dart';
import '../models/listing_options.dart';
import '../services/api_service.dart';
import '../services/geocoding_service.dart' show validCoordinates;
import '../services/location_service.dart';
import '../services/walking_route_service.dart';
import '../utils/listing_filters.dart';
import '../widgets/boarding_house_image.dart';
import '../widgets/listing_card.dart';
import '../widgets/map_layers.dart';
import '../widgets/ui.dart';
import '../design/tokens.dart';

const _mapGreen = BmColors.secondary;
const _mapDark = BmColors.primaryDark;

/// Renter map tab. Filters and map markers use the same local listing records.
class RenterMapScreen extends StatefulWidget {
  const RenterMapScreen({
    super.key,
    required this.houses,
    required this.savedHouses,
    required this.searchQuery,
    this.queryIds,
    required this.onSelect,
    required this.onToggleSaved,
  });

  final List<BoardingHouse> houses;
  final Set<String> savedHouses;
  final String searchQuery;

  /// Listing ids matching the Smart Search text, in relevance order; null when no text.
  final List<int>? queryIds;
  final ValueChanged<BoardingHouse> onSelect;
  final ValueChanged<String> onToggleSaved;

  @override
  State<RenterMapScreen> createState() => _RenterMapScreenState();
}

class _RenterMapScreenState extends State<RenterMapScreen> {
  ColorScheme get _colors => Theme.of(context).colorScheme;
  String _roomType = 'All room types';
  final _minimumPrice = TextEditingController(text: '0');
  final _maximumPrice = TextEditingController(text: '999999');
  final _distanceValue = TextEditingController();
  final _originName = TextEditingController();
  String _distanceUnit = 'km';
  LatLng? _userPosition;
  LatLng? _pickedOrigin;
  bool _pickingOrigin = false;
  bool _locating = false;
  final Set<String> _amenities = {};
  String? _selectedHouseKey;
  WalkingRoute? _selectedRoute;
  bool _routeLoading = false;
  String? _routeError;
  int _routeRequestId = 0;
  bool _distanceLoading = false;
  String? _distanceError;
  String? _distanceLoadingOrigin;
  int _distanceRequestId = 0;
  final Map<String, double?> _roadDistancesMeters = {};
  bool _listView = false;
  bool _searchedThisArea = false;
  LatLngBounds? _searchedBounds;
  final MapController _mapController = MapController();
  final _sheet = DraggableScrollableController();
  static const _sheetMin = .16;
  bool _phone = false;
  // Height of the phone map area; the results sheet sizes are fractions of it.
  double _phoneHeight = 0;
  // Hides the side panels / results sheet so the map fills the screen.
  bool _mapExpanded = false;
  // Shrinks the selected-house card to a slim bar so it doesn't hide the route.
  bool _popupCollapsed = false;
  // Lets the phone filter sheet (a separate route) rebuild when filters change.
  final _revision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _revision.value++;
  }
  MapLayerKind _layer = MapLayerKind.standard;
  bool _tilesFailed = false;
  int _tileGeneration = 0;
  bool _mapReady = false;
  double _zoom = 15;
  bool _sortByDistance = true;
  ListingOptions? _options;
  LatLng? get _distanceOrigin => _userPosition ?? _pickedOrigin;
  String? get _originKey => _distanceOrigin == null
      ? null
      : '${_distanceOrigin!.latitude.toStringAsFixed(6)},${_distanceOrigin!.longitude.toStringAsFixed(6)}';

  List<String> get _availableAmenities => widget.houses
      .expand((house) => house.amenities)
      .map((amenity) => amenity.trim())
      .where((amenity) => amenity.isNotEmpty)
      .toSet()
      .toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<String> get _availableRoomTypes => boardingRoomTypeOptions([
    ...?_options?.roomTypes.map((o) => o.label),
    ...widget.houses.expand((house) => house.displayRoomTypes),
  ]);

  bool get _priceRangeValid =>
      parsePriceInput(_minimumPrice.text, fallback: 0) <=
      parsePriceInput(_maximumPrice.text, fallback: 999999);

  @override
  void initState() {
    super.initState();
    BoardMapApi.instance.getListingOptions().then((options) {
      if (mounted) setState(() => _options = options);
    }).catchError((Object _) {});
  }

  /// Valid, non-placeholder coordinates only; (0, 0) and out-of-range points are not mapped.
  static bool _mappable(BoardingHouse house) =>
      house.latitude != null &&
      house.longitude != null &&
      validCoordinates(house.latitude!, house.longitude!) &&
      !(house.latitude == 0 && house.longitude == 0);

  /// Straight-line distance from the chosen origin, computed instantly on the device.
  double? _straightKm(BoardingHouse house) {
    final origin = _distanceOrigin;
    if (origin == null || !_mappable(house)) return null;
    return distanceBetweenKm(origin.latitude, origin.longitude, house.latitude, house.longitude);
  }

  bool _roomMatches(BoardingHouse house) {
    if (_roomType == 'All room types') return true;
    final key = _options?.roomType(_roomType)?.key;
    if (key != null && key.isNotEmpty) return house.typeKeys.contains(key);
    return house.displayRoomTypes.any((t) => normalizeRoomType(t) == normalizeRoomType(_roomType));
  }

  @override
  void dispose() {
    _sheet.dispose();
    _revision.dispose();
    _minimumPrice.dispose();
    _maximumPrice.dispose();
    _distanceValue.dispose();
    _originName.dispose();
    super.dispose();
  }

  List<BoardingHouse> get _filteredHouses {
    final minPrice = parsePriceInput(_minimumPrice.text, fallback: 0);
    final maxPrice = parsePriceInput(_maximumPrice.text, fallback: 999999);
    Iterable<BoardingHouse> pool = widget.houses;
    final ids = widget.queryIds;
    if (ids != null) {
      final byId = {for (final house in widget.houses) house.id: house};
      pool = ids.map((id) => byId[id]).whereType<BoardingHouse>();
    }
    final results = pool.where((house) {
      final low = (house.minPrice ?? house.price).round();
      final high = (house.maxPrice ?? house.price).round();
      final priceMatches = low <= maxPrice && high >= minPrice;
      final distanceInput = double.tryParse(_distanceValue.text.trim());
      final distanceLimit = distanceInput == null
          ? double.infinity
          : distanceInput * (_distanceUnit == 'm' ? 0.001 : 1);
      // Use the walking distance when it is known, otherwise the straight-line distance.
      final walkingMeters = _roadDistancesMeters[_houseDistanceKey(house)];
      final distance = walkingMeters != null ? walkingMeters / 1000 : _straightKm(house);
      final distanceMatches = distanceLimit.isInfinite ||
          _distanceOrigin == null ||
          (distance != null && distance <= distanceLimit);
      final amenitiesMatch = _amenities.every((amenity) => house.amenities
          .any((value) => value.trim().toLowerCase() == amenity.toLowerCase()));
      final areaMatches =
          _searchedBounds == null ||
          (_mappable(house) && _searchedBounds!.contains(LatLng(house.latitude!, house.longitude!)));
      return _roomMatches(house) &&
          priceMatches &&
          distanceMatches &&
          amenitiesMatch &&
          areaMatches;
    }).toList();
    if (_distanceOrigin != null && _sortByDistance) {
      results.sort((a, b) => (_straightKm(a) ?? double.infinity).compareTo(_straightKm(b) ?? double.infinity));
    }
    return results;
  }

  BoardingHouse? get _selectedHouse {
    for (final house in _filteredHouses) {
      if (boardingHouseFavoriteKey(house) == _selectedHouseKey) return house;
    }
    return null;
  }

  BoardingHouse? get _explicitlySelectedHouse {
    for (final house in widget.houses) {
      if (boardingHouseFavoriteKey(house) == _selectedHouseKey) return house;
    }
    return null;
  }

  String _houseDistanceKey(BoardingHouse house) =>
      '${_originKey ?? ''}|${boardingHouseFavoriteKey(house)}|${house.latitude},${house.longitude}';

  Future<void> _selectHouse(BoardingHouse house) async {
    // On phones, lower the results sheet so the selected pin and its preview are visible.
    if (_phone && _sheet.isAttached) {
      _sheet.animateTo(_sheetMin, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    }
    setState(() {
      _selectedHouseKey = boardingHouseFavoriteKey(house);
      _selectedRoute = null;
      _routeError = null;
      _popupCollapsed = false;
      _routeLoading = _distanceOrigin != null && house.latitude != null && house.longitude != null;
    });
    final origin = _distanceOrigin;
    final requestId = ++_routeRequestId;
    if (origin == null || house.latitude == null || house.longitude == null) return;
    try {
      final route = await WalkingRouteService.route(
        origin,
        LatLng(house.latitude!, house.longitude!),
      );
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _selectedRoute = route;
        _routeLoading = false;
        _roadDistancesMeters[_houseDistanceKey(house)] = route.distanceMeters;
      });
      _fitSelectedRoute();
    } catch (_) {
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _routeLoading = false;
        _routeError = 'Walking route is unavailable. Try again or open directions.';
      });
    }
  }

  /// Moves the camera so the whole walking route is visible in the part of the
  /// map that is not covered by the info card, the controls, or the sheet.
  void _fitSelectedRoute() {
    final route = _selectedRoute;
    final house = _selectedHouse;
    final origin = _distanceOrigin;
    if (!_mapReady || route == null || house == null || origin == null) return;
    if (house.latitude == null || house.longitude == null) return;
    final coordinates = [
      ...route.points,
      origin,
      LatLng(house.latitude!, house.longitude!),
    ];
    if (coordinates.length < 2) return;
    // Roughly how much room the info card takes at the bottom of the map.
    final cardSpace = _popupCollapsed ? 76.0 : (_phone ? 140.0 : 210.0);
    final sheetSpace = _phone && !_mapExpanded
        ? _phoneHeight * _sheetMin
        : 0.0;
    _mapController.fitCamera(CameraFit.coordinates(
      coordinates: coordinates,
      padding: EdgeInsets.fromLTRB(28, 76, 72, sheetSpace + cardSpace + 28),
      maxZoom: 18,
    ));
  }

  void _toggleMapExpanded() {
    setState(() => _mapExpanded = !_mapExpanded);
    // Wait for the new layout so the camera fits the new map size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitSelectedRoute();
    });
  }

  void _togglePopupCollapsed() {
    setState(() => _popupCollapsed = !_popupCollapsed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitSelectedRoute();
    });
  }

  Future<void> _loadRoadDistances() async {
    final origin = _distanceOrigin;
    final originKey = _originKey;
    if (origin == null || originKey == null) return;
    if (_distanceLoading && _distanceLoadingOrigin == originKey) return;
    final destinations = widget.houses
        .where((house) => house.latitude != null && house.longitude != null)
        .toList();
    if (destinations.isEmpty) return;
    final requestId = ++_distanceRequestId;
    setState(() {
      _distanceLoading = true;
      _distanceLoadingOrigin = originKey;
      _distanceError = null;
    });
    try {
      final distances = await WalkingRouteService.distances(
        origin,
        destinations.map((house) => LatLng(house.latitude!, house.longitude!)).toList(),
      );
      if (!mounted || requestId != _distanceRequestId || _originKey != originKey) return;
      setState(() {
        for (var index = 0; index < destinations.length; index++) {
          _roadDistancesMeters[_houseDistanceKey(destinations[index])] = distances[index];
        }
        _distanceLoading = false;
        _distanceLoadingOrigin = null;
      });
    } catch (_) {
      if (!mounted || requestId != _distanceRequestId || _originKey != originKey) return;
      setState(() {
        _distanceLoading = false;
        _distanceLoadingOrigin = null;
        _distanceError = 'Road distances could not be loaded. Check your connection and retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= 1080 && constraints.maxHeight >= 560;
        _phone = !wide;
        _phoneHeight = constraints.maxHeight;
        if (!wide) return _phoneLayout(constraints);

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _pageHeading(),
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_mapExpanded) ...[
                      SizedBox(width: 238, child: _filterPanel()),
                      const SizedBox(width: 14),
                    ],
                    Expanded(child: _mapPanel()),
                    if (!_mapExpanded) ...[
                      const SizedBox(width: 14),
                      SizedBox(width: 400, child: _resultsPanel()),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pageHeading() => const PageHeader(
    title: 'Explore the map',
    subtitle: 'See where each boarding house is, switch to satellite view, and find the places nearest to you.',
  );

  int get _activeFilterCount => [
    _roomType != 'All room types',
    _minimumPrice.text != '0' || _maximumPrice.text != '999999',
    _distanceValue.text.trim().isNotEmpty,
    _searchedBounds != null,
  ].where((active) => active).length + _amenities.length;

  /// Phones and tablets: full-screen map with a draggable results sheet.
  Widget _phoneLayout(BoxConstraints constraints) => Stack(children: [
    Positioned.fill(child: _mapCanvas()),
    if (!_mapExpanded) DraggableScrollableSheet(
      controller: _sheet,
      initialChildSize: .34,
      minChildSize: _sheetMin,
      maxChildSize: .92,
      snap: true,
      snapSizes: const [.34],
      builder: (context, controller) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(BmRadius.lg)),
          boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, -4))],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(BmRadius.lg)),
          child: CustomScrollView(controller: controller, slivers: [
          SliverToBoxAdapter(
            child: Column(children: [
              const SizedBox(height: 8),
              Container(width: 36, height: 4, decoration: BoxDecoration(color: Theme.of(context).colorScheme.outline, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.sm, BmSpace.xs, BmSpace.xs),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_distanceOrigin == null ? 'Boarding houses' : 'Boarding houses near you', style: Theme.of(context).textTheme.titleMedium),
                      Text('${_filteredHouses.length} ${_filteredHouses.length == 1 ? 'place' : 'places'} · drag up to see more',
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  if (_distanceOrigin != null)
                    TextButton(
                      onPressed: () => setState(() => _sortByDistance = !_sortByDistance),
                      child: Text(_sortByDistance ? 'Nearest first ✓' : 'Nearest first'),
                    ),
                ]),
              ),
            ]),
          ),
          if (_filteredHouses.isEmpty)
            SliverToBoxAdapter(child: _emptyResults())
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(BmSpace.md, 0, BmSpace.md, BmSpace.lg),
              sliver: SliverList.separated(
                itemCount: _filteredHouses.length,
                separatorBuilder: (_, _) => const SizedBox(height: BmSpace.sm),
                itemBuilder: (_, index) => _listingCard(_filteredHouses[index]),
              ),
            ),
        ]),
        ),
      ),
    ),
  ]);

  Future<void> _openFilterSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * .85,
      child: Column(children: [
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _revision,
            builder: (_, _, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: BmSpace.sm),
              child: _filterPanel(),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(BmSpace.md),
            child: ValueListenableBuilder<int>(
              valueListenable: _revision,
              builder: (_, _, _) => SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text('Show ${_filteredHouses.length} ${_filteredHouses.length == 1 ? 'place' : 'places'}'),
                ),
              ),
            ),
          ),
        ),
      ]),
    ),
  );

  Widget _surface({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(16),
  }) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      boxShadow: const [
        BoxShadow(
          color: Color(0x08003D2D),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    // List tiles paint ink on the nearest Material, so give them one inside the decoration.
    child: Material(type: MaterialType.transparency, child: child),
  );

  Widget _filterPanel() => _surface(
    padding: const EdgeInsets.fromLTRB(15, 14, 15, 15),
    child: LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.filter_list_rounded,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Filter Search',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _fieldLabel('Location'),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: Row(children: [
                  Icon(Icons.location_on_outlined, color: Theme.of(context).colorScheme.primary, size: 18),
                  const SizedBox(width: 8),
                  const Flexible(child: Text('Cabadbaran City', overflow: TextOverflow.ellipsis)),
                ]),
              ),
              const SizedBox(height: 13),
              _fieldLabel('Monthly price (PHP)'),
              Row(
                children: [
                  Expanded(child: _priceInput(_minimumPrice, 'Minimum')),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 7),
                    child: Text('to'),
                  ),
                  Expanded(child: _priceInput(_maximumPrice, 'Maximum')),
                ],
              ),
              if (!_priceRangeValid)
                Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: Text(
                    'Minimum price must not exceed maximum price.',
                    style: TextStyle(color: _colors.error, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 13),
              _fieldLabel('Room Type'),
              _dropdown<String>(
                value: _roomType,
                items: ['All room types', ..._availableRoomTypes],
                onChanged: (value) => setState(() => _roomType = value!),
              ),
              const SizedBox(height: 13),
              _fieldLabel(_userPosition != null
                  ? 'Walking distance from your location'
                  : _pickedOrigin != null
                      ? 'Walking distance from map point'
                      : 'Walking distance from a map point'),
              Row(
                children: [
                  Expanded(child: TextField(
                    controller: _distanceValue,
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: 'Any', isDense: true),
                  )),
                  const SizedBox(width: 8),
                  SizedBox(width: 76, child: _dropdown<String>(
                    value: _distanceUnit,
                    items: const ['km', 'm'],
                    onChanged: (value) => setState(() => _distanceUnit = value!),
                  )),
                ],
              ),
              const SizedBox(height: 5),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _pickingOrigin = !_pickingOrigin;
                  if (_pickingOrigin) _listView = false;
                }),
                icon: Icon(_pickingOrigin ? Icons.close : Icons.add_location_alt_outlined, size: 17),
                label: Text(_pickingOrigin
                    ? 'Cancel map selection'
                    : _pickedOrigin == null
                        ? 'Choose a landmark on map'
                        : 'Change map point'),
              ),
              if (_pickedOrigin != null && _userPosition == null) ...[
                const SizedBox(height: 4),
                TextField(
                  controller: _originName,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Landmark name (optional)',
                    hintText: 'For example, CSU campus',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Map pin: ${_pickedOrigin!.latitude.toStringAsFixed(5)}, ${_pickedOrigin!.longitude.toStringAsFixed(5)}',
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (_distanceValue.text.trim().isNotEmpty && _distanceOrigin == null)
              Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Choose a map point or use your location to apply this distance.',
                    style: TextStyle(fontSize: 13, color: _colors.error),
                  ),
                ),
              if (_distanceLoading)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Calculating walking distances along mapped roads…', style: TextStyle(fontSize: 13)),
                ),
              if (_distanceError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_distanceError!, style: TextStyle(fontSize: 13, color: _colors.error)),
                ),
              if (_pickingOrigin)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Tap the map near a landmark or your planned stay.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              const SizedBox(height: 13),
              _fieldLabel('Amenities from owner listings'),
              if (_availableAmenities.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Owners have not listed amenities yet.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ..._availableAmenities.map(
                (amenity) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  visualDensity: VisualDensity.compact,
                  activeColor: _colors.primary,
                  title: Row(
                    children: [
                      Icon(
                        _amenityIcon(amenity),
                        size: 15,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          amenity,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  value: _amenities.contains(amenity),
                  onChanged: (checked) => setState(() {
                    if (checked == true) {
                      _amenities.add(amenity);
                    } else {
                      _amenities.remove(amenity);
                    }
                  }),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    if (_distanceValue.text.trim().isNotEmpty && _distanceOrigin != null) {
                      await _loadRoadDistances();
                    }
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${_filteredHouses.length} matching boarding houses found.',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.filter_alt_outlined, size: 18),
                  label: const Text('Apply Filters'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _mapGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Clear Filters'),

                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );

  Widget _dropdown<T extends String>({
    required T value,
    required List<T> items,
    required ValueChanged<T?> onChanged,
    IconData? icon,
  }) => Container(
    height: 42,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 17),
          const SizedBox(width: 7),
        ],
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              items: items
                  .map(
                    (item) => DropdownMenuItem(
                      value: item,
                      child: Text(item, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _priceInput(TextEditingController controller, String hint) =>
      Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(9),
        ),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontSize: 12),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: hint,
            // The container draws the box; switch off every theme border and fill too,
            // or the theme's enabled/focused borders draw a second box inside it.
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 13),
          ),
        ),
      );

  Widget _mapPanel() => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          _mapToolbar(),
          Expanded(child: _listView ? _mapListView() : _mapCanvas()),
        ],
      ),
    ),
  );

  Widget _mapToolbar() => Container(
    height: 54,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    color: Theme.of(context).colorScheme.surface,
    // Scrolls sideways instead of overflowing on narrow screens.
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
      children: [
        _viewButton(
          'Map View',
          Icons.map_outlined,
          selected: !_listView,
          onTap: () => setState(() => _listView = false),
        ),
        const SizedBox(width: 6),
        _viewButton(
          'List View',
          Icons.grid_view_rounded,
          selected: _listView,
          onTap: () => setState(() => _listView = true),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            final camera = _mapController.camera;
            _searchedBounds = camera.visibleBounds;
            _searchedThisArea = true;
          }),
          icon: const Icon(Icons.search_rounded, size: 17),
          label: Text(_searchedThisArea ? 'Area updated' : 'Search this area'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.primary,
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    ),
    ),
  );

  Widget _viewButton(
    String text,
    IconData icon, {
    required bool selected,
    required VoidCallback onTap,
  }) => TextButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 16),
    label: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    ),
    style: TextButton.styleFrom(
      foregroundColor: selected
          ? Theme.of(context).colorScheme.onPrimary
          : Theme.of(context).colorScheme.onSurface,
      backgroundColor: selected
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    ),
  );

  Widget _mapCanvas() {
    final houses = _filteredHouses;
    final mappedHouses = houses
        .where((house) => house.latitude != null && house.longitude != null)
        .toList();
    final selected = _selectedHouse;
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: cabadbaranCenter,
            initialZoom: 15,
            maxZoom: 20,
            onMapReady: () => setState(() {
              _mapReady = true;
              _zoom = _mapController.camera.zoom;
            }),
            onPositionChanged: (camera, _) {
              // Re-cluster only when the zoom level changes noticeably.
              if ((camera.zoom - _zoom).abs() >= .5) setState(() => _zoom = camera.zoom);
            },
            onTap: (_, point) {
              if (!_pickingOrigin) return;
              _setDistanceOrigin(point);
            },
            backgroundColor: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest,
          ),
          children: [
            ...boardMapTileLayers(_layer, generation: _tileGeneration, onTileError: () {
              if (!_tilesFailed && mounted) setState(() => _tilesFailed = true);
            }),
            if (_selectedRoute != null && selected != null)
              PolylineLayer(polylines: [Polyline(
                points: _selectedRoute!.points,
                color: _mapGreen,
                strokeWidth: 5,
              )]),
            if (_userPosition != null)
              MarkerLayer(markers: [Marker(
                point: _userPosition!,
                width: 38,
                height: 38,
                child: const Icon(Icons.my_location, color: Colors.blue, size: 30),
              )]),
            if (_pickedOrigin != null && _userPosition == null)
              MarkerLayer(markers: [Marker(
                point: _pickedOrigin!,
                width: 42,
                height: 46,
                child: const Icon(Icons.location_pin, color: Color(0xFFEA6A35), size: 40),
              )]),
            MarkerLayer(markers: _clusterMarkers(mappedHouses)),
            MarkerLayer(
              markers: _unclustered(mappedHouses)
                  .map(
                    (house) => Marker(
                      point: LatLng(house.latitude!, house.longitude!),
                      width: 120,
                      height: 40,
                      child: GestureDetector(
                        onTap: () {
                          final point = LatLng(house.latitude!, house.longitude!);
                          if (_pickingOrigin) {
                            _setDistanceOrigin(point, label: house.name);
                          } else {
                            _selectHouse(house);
                          }
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: house.availableRooms == 0
                                ? BmColors.errorText
                                : _mapGreen,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: boardingHouseFavoriteKey(house) == _selectedHouseKey ? const Color(0xFFFFC107) : Colors.white,
                              width: boardingHouseFavoriteKey(house) == _selectedHouseKey ? 3 : 2,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33003D2D),
                                blurRadius: 5,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(left: 9),
                                child: Icon(
                                  Icons.home_work_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  child: Text(
                                    house.availableRooms == 0
                                        ? 'FULL'
                                        : '₱${formatPeso(house.minPrice ?? house.price)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            boardMapAttribution(_layer, extra: 'Walking routes via FOSSGIS / OSRM'),
          ],
        ),
        Positioned(
          top: 12,
          left: 12,
          right: 64,
          child: Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
            if (_phone)
              MapFloatingSurface(
                child: InkWell(
                  onTap: _openFilterSheet,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Badge(isLabelVisible: _activeFilterCount > 0, label: Text('$_activeFilterCount'), child: const Icon(Icons.tune, size: 20)),
                      const SizedBox(width: 8),
                      const Text('Filters', style: TextStyle(fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            MapLayerSelector(
              value: _layer,
              compact: MediaQuery.sizeOf(context).width < 1300,
              onChanged: (kind) => setState(() {
                _layer = kind;
                _tilesFailed = false;
              }),
            ),
          ]),
        ),
        if (_tilesFailed)
          Positioned(
            left: 14,
            right: 70,
            bottom: 34,
            child: MapTilesUnavailableBanner(
              onRetry: () => setState(() {
                _tilesFailed = false;
                _tileGeneration++;
              }),
              onSwitchToStandard: _layer == MapLayerKind.standard
                  ? null
                  : () => setState(() {
                      _layer = MapLayerKind.standard;
                      _tilesFailed = false;
                    }),
            ),
          ),
        if (mappedHouses.isEmpty)
          Positioned(
            top: 70,
            left: 14,
            right: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface
                    .withValues(alpha: .96),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Text(
                houses.isEmpty ? 'No active boarding houses to show yet.' : 'No map pins yet. Owners can add coordinates to their listing.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        if (_pickingOrigin)
          Positioned(
            top: 70,
            left: 14,
            right: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .96),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Tap a landmark or the place you want to measure from.',
                style: TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer),
              ),
            ),
          ),
        if (selected != null &&
            selected.latitude != null &&
            selected.longitude != null)
          _phone
              ? Positioned(
                  left: 12,
                  right: 12,
                  // Sit just above the collapsed results sheet (or the bottom edge when expanded).
                  bottom: _mapExpanded ? 16 : _phoneHeight * _sheetMin + 12,
                  child: _mapPopup(selected),
                )
              : Positioned(left: 14, bottom: 34, child: _mapPopup(selected)),
        Positioned(
          right: 12,
          top: 14,
          child: Column(
            children: [
              _mapControl(Icons.add_rounded, 'Zoom in', () {
                final camera = _mapController.camera;
                _mapController.move(
                  camera.center,
                  (camera.zoom + 1).clamp(1, 19),
                );
              }),
              const SizedBox(height: 4),
              _mapControl(Icons.remove_rounded, 'Zoom out', () {
                final camera = _mapController.camera;
                _mapController.move(
                  camera.center,
                  (camera.zoom - 1).clamp(1, 19),
                );
              }),
              const SizedBox(height: 8),
              _mapControl(
                _locating ? Icons.hourglass_top_rounded : Icons.my_location_rounded,
                _userPosition == null ? 'Use my location' : 'Turn off my location',
                _locating ? () {} : _toggleMyLocation,
              ),
              const SizedBox(height: 8),
              _mapControl(
                _mapExpanded ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                _mapExpanded ? 'Exit full map' : 'Expand map',
                _toggleMapExpanded,
              ),
              if (_selectedRoute != null && selected != null) ...[
                const SizedBox(height: 8),
                _mapControl(Icons.route_rounded, 'Show whole route', _fitSelectedRoute),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static const _clusterCellPixels = 56.0;

  /// Groups markers that would overlap at the current zoom (or share a location).
  Map<String, List<BoardingHouse>> _cells(List<BoardingHouse> houses) {
    final cells = <String, List<BoardingHouse>>{};
    if (!_mapReady) {
      for (final house in houses) {
        cells['${house.id}'] = [house];
      }
      return cells;
    }
    final camera = _mapController.camera;
    for (final house in houses) {
      final point = camera.projectAtZoom(LatLng(house.latitude!, house.longitude!), _zoom);
      final key = _zoom >= 17.5
          ? '${house.latitude!.toStringAsFixed(5)},${house.longitude!.toStringAsFixed(5)}'
          : '${(point.dx / _clusterCellPixels).floor()}:${(point.dy / _clusterCellPixels).floor()}';
      cells.putIfAbsent(key, () => []).add(house);
    }
    return cells;
  }

  List<BoardingHouse> _unclustered(List<BoardingHouse> houses) => [
    for (final cell in _cells(houses).values)
      if (cell.length == 1 || cell.any((h) => boardingHouseFavoriteKey(h) == _selectedHouseKey)) ...cell,
  ];

  List<Marker> _clusterMarkers(List<BoardingHouse> houses) => [
    for (final cell in _cells(houses).values)
      if (cell.length > 1 && cell.every((h) => boardingHouseFavoriteKey(h) != _selectedHouseKey))
        Marker(
          point: LatLng(
            cell.map((h) => h.latitude!).reduce((a, b) => a + b) / cell.length,
            cell.map((h) => h.longitude!).reduce((a, b) => a + b) / cell.length,
          ),
          width: 54,
          height: 54,
          child: Semantics(
            button: true,
            label: '${cell.length} boarding houses here. Tap to zoom in.',
            child: GestureDetector(
              onTap: () {
                final sameSpot = cell.every((h) => h.latitude == cell.first.latitude && h.longitude == cell.first.longitude);
                if (sameSpot || _zoom >= 18.5) {
                  _showClusterList(cell);
                } else {
                  _mapController.fitCamera(CameraFit.coordinates(
                    coordinates: [for (final h in cell) LatLng(h.latitude!, h.longitude!)],
                    padding: const EdgeInsets.all(80),
                    maxZoom: 19,
                  ));
                }
              },
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _mapDark,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 6, offset: Offset(0, 2))],
                ),
                child: Text('${cell.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
              ),
            ),
          ),
        ),
  ];

  void _showClusterList(List<BoardingHouse> houses) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text('${houses.length} boarding houses at this spot', style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final house in houses)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ListingCard(
              house: house,
              compact: true,
              distanceLabel: _distanceLabelOrNull(house),
              onView: () {
                Navigator.pop(sheetContext);
                widget.onSelect(house);
              },
            ),
          ),
      ],
    ),
  );

  void _closePopup() => setState(() {
    _selectedHouseKey = null;
    _selectedRoute = null;
    _popupCollapsed = false;
  });

  /// Slim version of the info card so the route underneath stays visible.
  Widget _collapsedPopup(BoardingHouse house) => Material(
    color: Theme.of(context).colorScheme.surface,
    elevation: 4,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _togglePopupCollapsed,
      child: Container(
        width: _phone ? null : 320,
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Row(children: [
          Icon(Icons.home_work_rounded, size: 20, color: _mapGreen),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  house.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                Text(
                  _selectedRoute != null
                      ? 'Walking route · ${_formatDistance(_selectedRoute!.distanceMeters)}'
                      : _routeLoading
                          ? 'Calculating walking route…'
                          : '${house.priceLabel} / month',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Show details',
            onPressed: _togglePopupCollapsed,
            icon: const Icon(Icons.expand_less_rounded),
          ),
          IconButton(
            tooltip: 'Close preview',
            onPressed: _closePopup,
            icon: const Icon(Icons.close),
          ),
        ]),
      ),
    ),
  );

  Widget _mapPopup(BoardingHouse house) {
    if (_popupCollapsed) return _collapsedPopup(house);
    return _phone ? _phonePopup(house) : _desktopPopup(house);
  }

  String? get _routeStatusText {
    if (_selectedRoute != null) return '${_formatDistance(_selectedRoute!.distanceMeters)} walk';
    if (_routeLoading) return 'Finding route…';
    return null;
  }

  /// Short card for small screens: keeps most of the map (and the route) visible.
  Widget _phonePopup(BoardingHouse house) {
    final scheme = Theme.of(context).colorScheme;
    final straight = _straightKm(house);
    final details = [
      ?_routeStatusText,
      if (straight != null) '${straight.toStringAsFixed(1)} km straight',
      house.availabilityLabel,
    ].join(' · ');
    return Material(
      color: scheme.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            BoardingHouseImage(house: house, width: 52, height: 52, borderRadius: BorderRadius.circular(8)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(house.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text('${house.priceLabel} / month',
                    style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 13)),
                Text(
                  _routeError ?? details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: _routeError != null
                        ? Colors.deepOrange
                        : house.availableRooms == 0 ? const Color(0xFFB3261E) : scheme.onSurfaceVariant,
                  ),
                ),
              ]),
            ),
            IconButton(
              tooltip: 'Minimize to see the route',
              visualDensity: VisualDensity.compact,
              onPressed: _togglePopupCollapsed,
              icon: const Icon(Icons.expand_more_rounded),
            ),
            IconButton(
              tooltip: 'Close preview',
              visualDensity: VisualDensity.compact,
              onPressed: _closePopup,
              icon: const Icon(Icons.close),
            ),
          ]),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(children: [
              if (_distanceOrigin != null && house.latitude != null && house.longitude != null) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openBoardMapDirections(
                      _distanceOrigin!.latitude,
                      _distanceOrigin!.longitude,
                      house.latitude!,
                      house.longitude!,
                    ),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.directions_walk, size: 16),
                    label: const Text('Directions'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: () => widget.onSelect(house),
                  style: FilledButton.styleFrom(
                    backgroundColor: _mapGreen,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('View Details'),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _desktopPopup(BoardingHouse house) => Container(
    width: 320,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      boxShadow: const [
        BoxShadow(
          color: Color(0x22000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      children: [
        BoardingHouseImage(
          house: house,
          width: 84,
          height: 84,
          borderRadius: BorderRadius.circular(10),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                house.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                '${house.priceLabel} / month',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              Text(
                house.availabilityLabel,
                style: TextStyle(
                  color: house.availableRooms == 0
                      ? const Color(0xFFB3261E)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
              Text(
                '${house.displayRoomTypes.join(', ')} · ${house.barangay.isEmpty ? house.location : 'Brgy. ${house.barangay}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (_straightKm(house) != null)
                Text('${_straightKm(house)!.toStringAsFixed(1)} km straight-line', style: const TextStyle(fontSize: 13)),
              if (_selectedRoute != null)
                Text(
                  'Walking route · ${_formatDistance(_selectedRoute!.distanceMeters)}',
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
                )
              else if (_routeLoading)
                const Text('Calculating walking route…', style: TextStyle(fontSize: 13))
              else if (_routeError != null)
                Text(_routeError!, style: const TextStyle(fontSize: 13, color: Colors.deepOrange))
              else if (_distanceOrigin == null)
                const Text('Use "my location" or pick a landmark to see walking distance.', style: TextStyle(fontSize: 13)),
              if (_distanceOrigin != null && house.latitude != null && house.longitude != null)
                TextButton.icon(
                  onPressed: () => openBoardMapDirections(
                    _distanceOrigin!.latitude,
                    _distanceOrigin!.longitude,
                    house.latitude!,
                    house.longitude!,
                  ),
                  icon: const Icon(Icons.directions_walk, size: 15),
                  label: const Text('Directions'),
                ),
              const SizedBox(height: 5),
              Row(children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => widget.onSelect(house),
                    style: FilledButton.styleFrom(backgroundColor: _mapGreen, foregroundColor: Colors.white),
                    child: const Text('View Details'),
                  ),
                ),
                IconButton(
                  tooltip: 'Minimize to see the route',
                  onPressed: _togglePopupCollapsed,
                  icon: const Icon(Icons.expand_more_rounded),
                ),
                IconButton(
                  tooltip: 'Close preview',
                  onPressed: _closePopup,
                  icon: const Icon(Icons.close),
                ),
              ]),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _mapControl(IconData icon, String tooltip, VoidCallback onPressed) => MapFloatingSurface(
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: Theme.of(context).colorScheme.onSurface, size: 22),
    ),
  );

  Widget _mapListView() => _filteredHouses.isEmpty
      ? _emptyResults()
      : ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: _filteredHouses.length,
          separatorBuilder: (_, _) => const SizedBox(height: 9),
          itemBuilder: (context, index) => _listingCard(_filteredHouses[index]),
        );

  Widget _resultsPanel() => _surface(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _distanceOrigin == null ? 'Boarding Houses' : 'Boarding Houses Near You',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              '${_filteredHouses.length} ${_filteredHouses.length == 1 ? 'result' : 'results'}',
              style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        if (_distanceOrigin == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Tap the location button on the map to see the nearest places first.',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          )
        else
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Nearest first'),
            value: _sortByDistance,
            onChanged: (value) => setState(() => _sortByDistance = value),
          ),
        const Divider(height: 18),
        Expanded(
          child: _filteredHouses.isEmpty
              ? _emptyResults()
              : ListView.separated(
                  itemCount: _filteredHouses.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _listingCard(_filteredHouses[index]),
                ),
        ),
      ],
    ),
  );

  String? _distanceLabelOrNull(BoardingHouse house) {
    final walking = _roadDistancesMeters[_houseDistanceKey(house)];
    if (walking != null) return '${_formatDistance(walking)} walk';
    final straight = _straightKm(house);
    if (straight == null) return null;
    final from = _userPosition != null ? 'you' : (_originName.text.trim().isEmpty ? 'map point' : _originName.text.trim());
    return '${straight < 1 ? '${(straight * 1000).round()} m' : '${straight.toStringAsFixed(1)} km'} from $from (straight-line)';
  }

  Widget _listingCard(BoardingHouse house) => ListingCard(
    house: house,
    compact: true,
    selected: boardingHouseFavoriteKey(house) == _selectedHouseKey,
    saved: widget.savedHouses.contains(boardingHouseFavoriteKey(house)),
    onSave: () => widget.onToggleSaved(boardingHouseFavoriteKey(house)),
    distanceLabel: _distanceLabelOrNull(house),
    onTap: () {
      _selectHouse(house);
      if (_mappable(house) && !_listView) {
        _mapController.move(LatLng(house.latitude!, house.longitude!), _zoom < 16 ? 17 : _zoom);
      }
    },
    onView: () => widget.onSelect(house),
  );

  Widget _emptyResults() => const Center(
    child: Padding(
      padding: EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off_rounded, color: _mapGreen, size: 34),
          SizedBox(height: 8),
          Text(
            'No matching boarding houses.',
            textAlign: TextAlign.center,
            style: TextStyle( fontSize: 12),
          ),
        ],
      ),
    ),
  );

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final result = await getBoardMapPosition();
    final position = result.position;
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (position != null) {
        _routeRequestId++;
        _userPosition = LatLng(position.latitude, position.longitude);
        _searchedBounds = null;
        _searchedThisArea = false;
        _mapController.move(_userPosition!, 15);
      }
    });
    final failure = result.failure;
    if (failure != null) {
      _showLocationFailure(failure);
    } else {
      await _loadRoadDistances();
      final selected = _explicitlySelectedHouse;
      if (selected != null) await _selectHouse(selected);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Your location is marked. The nearest boarding houses are listed first.'),
      ));
    }
  }

  void _showLocationFailure(LocationFailure failure) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(locationFailureMessage(failure, web: kIsWeb)),
      action: canOpenLocationSettingsFor(failure)
          ? SnackBarAction(label: 'Settings', onPressed: () => openLocationSettingsFor(failure))
          : null,
    ));
  }

  void _setDistanceOrigin(LatLng point, {String? label}) {
    setState(() {
      _routeRequestId++;
      _distanceRequestId++;
      _distanceLoading = false;
      _distanceLoadingOrigin = null;
      _pickedOrigin = point;
      _userPosition = null;
      _originName.text = label ?? '';
      _pickingOrigin = false;
      _selectedRoute = null;
      _routeError = null;
    });
    _loadRoadDistances();
    final selected = _explicitlySelectedHouse;
    if (selected != null) _selectHouse(selected);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(label == null
          ? 'Distance origin set to the map point.'
          : 'Distance origin set to $label.'),
    ));
  }

  void _toggleMyLocation() {
    if (_userPosition == null) {
      _useMyLocation();
      return;
    }
    setState(() {
      _routeRequestId++;
      _userPosition = null;
      _selectedRoute = null;
      _routeError = null;
      if (_pickedOrigin != null) _mapController.move(_pickedOrigin!, 15);
    });
    if (_distanceOrigin != null) _loadRoadDistances();
    final selected = _explicitlySelectedHouse;
    if (selected != null) _selectHouse(selected);
  }

  void _clearFilters() {
    setState(() {
      _roomType = 'All room types';
      _distanceValue.clear();
      _distanceUnit = 'km';
      _minimumPrice.text = '0';
      _maximumPrice.text = '999999';
      _amenities.clear();
      _searchedBounds = null;
      _searchedThisArea = false;
      _userPosition = null;
      _pickedOrigin = null;
      _originName.clear();
      _pickingOrigin = false;
      _selectedHouseKey = null;
      _selectedRoute = null;
      _routeError = null;
      _routeRequestId++;
      _distanceRequestId++;
      _distanceLoading = false;
      _distanceLoadingOrigin = null;
    });
  }

  static IconData _amenityIcon(String amenity) => switch (amenity) {
    'Wi-Fi' => Icons.wifi_rounded,
    'CR' || 'Own CR' => Icons.wc_rounded,
    'Aircon' => Icons.ac_unit_rounded,
    'Laundry' => Icons.local_laundry_service_outlined,
    'Kitchen' => Icons.restaurant_outlined,
    _ => Icons.check_circle_outline,
  };
}
