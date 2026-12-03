import 'dart:async';

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/ui.dart';

import '../models/boarding_house.dart';
import '../models/listing_options.dart';
import '../utils/listing_filters.dart';
import '../widgets/listing_card.dart';
import '../widgets/listing_details.dart';
import 'inquiry_screens.dart';
import 'issue_reports_screen.dart' show NotificationBell;
import 'renter_map_screen.dart';
import 'renter_profile_screen.dart';
import 'renter_recommendations_screen.dart';
import 'renter_saved_screen.dart';
import 'login_screen.dart';
import 'portal_feature_screens.dart';


const _any = 'Any';

class RenterHomeScreen extends StatefulWidget {
  const RenterHomeScreen({super.key, this.initialNav = 0});

  /// Tab to open first (0 Home, 1 Map, 2 For you, 3 Saved, 4 Inquiries, 5 Profile, 6 Settings).
  final int initialNav;

  @override
  State<RenterHomeScreen> createState() => _RenterHomeScreenState();
}

class _RenterHomeScreenState extends State<RenterHomeScreen> {
  // Navigation: 0 Home, 1 Map, 2 Match, 3 Saved, 4 Inquiries, 5 Profile, 6 Settings.
  late int _nav = widget.initialNav;
  final _search = TextEditingController();
  final _minPrice = TextEditingController(text: '0');
  final _maxPrice = TextEditingController(text: '999999');
  String _roomType = 'Any room';
  String _propertyType = _any;
  String _barangay = _any;
  String _gender = _any;
  bool _availableOnly = false;
  bool _filtersOpen = false;
  String _homeSort = 'Best match';
  final String _location = 'Cabadbaran City';
  final Set<String> _amenities = {};
  final Set<String> _saved = {};
  ListingOptions? _options;

  final List<BoardingHouse> _houses = [];
  final List<BoardingHouse> _recommendations = [];
  bool _apiLoading = true;
  String? _apiError;
  int _unreadInquiries = 0;

  // Smart Search: the backend matches text (synonyms, room types, misspellings) and returns
  // listing ids in relevance order; the structured filters below are applied on top.
  List<int>? _queryIds;
  bool _querying = false;
  String? _queryError;
  Timer? _queryDebounce;
  int _queryGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadApiData();
  }

  Future<void> _loadApiData() async {
    List<BoardingHouse> listings;
    try {
      listings = (await BoardMapApi.instance.getHouses())
          .map(BoardingHouse.fromJson)
          .toList();
      if (!mounted) return;
      setState(() {
        _houses
          ..clear()
          ..addAll(listings);
        _apiLoading = false;
        _apiError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _apiLoading = false;
        _apiError = error.toString();
      });
      return;
    }
    if (_search.text.trim().isNotEmpty) _runQuery();

    try {
      final options = await BoardMapApi.instance.getListingOptions();
      if (mounted) setState(() => _options = options);
    } catch (_) {
      // Filters fall back to values found in the listings.
    }

    try {
      final favorites = await BoardMapApi.instance.getFavorites();
      if (!mounted) return;
      setState(() {
        _saved
          ..clear()
          ..addAll(favorites.map((row) => boardingHouseFavoriteKey(
                BoardingHouse.fromJson(row),
              )));
      });
    } catch (_) {
      // Listing search remains useful when the optional saved-list request fails.
    }

    await _loadUnreadInquiries();

    try {
      final recommended = await BoardMapApi.instance.getRecommendations();
      if (!mounted) return;
      setState(() {
        _recommendations
          ..clear()
          ..addAll(recommended.map(BoardingHouse.fromJson));
      });
    } catch (_) {
      // Recommendations are optional; they must not hide loaded listings.
    }
  }

  Future<void> _loadUnreadInquiries() async {
    try {
      final inquiries = await BoardMapApi.instance.getMyInquiries();
      if (mounted) setState(() => _unreadInquiries = inquiries.where((i) => i['unread'] == true).length);
    } catch (_) {
      // The badge is optional.
    }
  }

  void _onQueryChanged(String _) {
    _queryDebounce?.cancel();
    _queryDebounce = Timer(const Duration(milliseconds: 400), _runQuery);
  }

  Future<void> _runQuery() async {
    _queryDebounce?.cancel();
    final query = _search.text.trim();
    final generation = ++_queryGeneration;
    if (query.isEmpty) {
      setState(() {
        _queryIds = null;
        _querying = false;
        _queryError = null;
      });
      return;
    }
    setState(() => _querying = true);
    try {
      final rows = await BoardMapApi.instance.getHouses(query: query, pageSize: 100);
      if (!mounted || generation != _queryGeneration) return;
      setState(() {
        _queryIds = [for (final row in rows) (row['id'] as num).toInt()];
        _querying = false;
        _queryError = null;
      });
    } catch (error) {
      if (!mounted || generation != _queryGeneration) return;
      setState(() {
        _querying = false;
        _queryError = 'Search is unavailable: $error';
      });
    }
  }

  @override
  void dispose() {
    _queryDebounce?.cancel();
    _search.dispose();
    _minPrice.dispose();
    _maxPrice.dispose();
    super.dispose();
  }

  bool _roomMatches(BoardingHouse house) {
    if (_roomType == 'Any room') return true;
    final key = _options?.roomType(_roomType)?.key;
    if (key != null && key.isNotEmpty) return house.typeKeys.contains(key);
    return house.displayRoomTypes.any((t) => normalizeRoomType(t) == normalizeRoomType(_roomType));
  }

  bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  /// Houses after text search and every filter, in display order.
  List<BoardingHouse> get _filtered {
    final min = parsePriceInput(_minPrice.text, fallback: 0);
    final max = parsePriceInput(_maxPrice.text, fallback: 999999);
    Iterable<BoardingHouse> pool = _houses;
    final ids = _queryIds;
    if (ids != null) {
      final byId = {for (final house in _houses) house.id: house};
      pool = ids.map((id) => byId[id]).whereType<BoardingHouse>();
    }
    final results = pool.where((h) {
      final low = (h.minPrice ?? h.price).round();
      final high = (h.maxPrice ?? h.price).round();
      final priceMatch = low <= max && high >= min;
      final amenityMatch = _amenities.every((a) => h.amenities.any((value) => _same(value, a)));
      return priceMatch &&
          _roomMatches(h) &&
          amenityMatch &&
          (_propertyType == _any || _same(h.propertyType, _propertyType)) &&
          (_barangay == _any || _same(h.barangay, _barangay)) &&
          (_gender == _any || _same(h.genderPolicy, _gender)) &&
          (!_availableOnly || !h.isFull);
    }).toList();
    switch (_homeSort) {
      case 'Price: low to high':
        results.sort((a, b) => (a.minPrice ?? a.price).compareTo(b.minPrice ?? b.price));
      case 'Price: high to low':
        results.sort((a, b) => (b.minPrice ?? b.price).compareTo(a.minPrice ?? a.price));
      case 'Most rooms available':
        results.sort((a, b) => b.availableRooms.compareTo(a.availableRooms));
      case 'Recently added':
        results.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      default:
        // Best match: search relevance order, then listings with vacancies first.
        if (ids == null) results.sort((a, b) => (a.isFull ? 1 : 0).compareTo(b.isFull ? 1 : 0));
    }
    return results;
  }

  bool get _hasActiveFilters => _search.text.trim().isNotEmpty ||
      _minPrice.text != '0' || _maxPrice.text != '999999' ||
      _roomType != 'Any room' || _amenities.isNotEmpty || _propertyType != _any ||
      _barangay != _any || _gender != _any || _availableOnly;

  bool get _priceRangeValid =>
      parsePriceInput(_minPrice.text, fallback: 0) <=
      parsePriceInput(_maxPrice.text, fallback: 999999);

  List<String> get _availableAmenities => _houses
      .expand((house) => house.amenities)
      .map((amenity) => amenity.trim())
      .where((amenity) => amenity.isNotEmpty)
      .toSet()
      .toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<String> get _availableRoomTypes => boardingRoomTypeOptions([
    ...?_options?.roomTypes.map((o) => o.label),
    ..._houses.expand((house) => house.displayRoomTypes),
  ]);

  List<String> _distinct(Iterable<String> values) {
    final seen = <String, String>{};
    for (final value in values) {
      final cleaned = value.trim();
      if (cleaned.isNotEmpty) seen.putIfAbsent(cleaned.toLowerCase(), () => cleaned);
    }
    return seen.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  static const _quickSearches = ['Dormitory', 'Bedspace', 'Private room', 'Female only', 'With Wi-Fi'];

  List<ShellDestination> get _destinations => [
    const ShellDestination(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Home', group: 'Discover'),
    const ShellDestination(icon: Icons.map_outlined, selectedIcon: Icons.map, label: 'Explore map', group: 'Discover'),
    const ShellDestination(icon: Icons.auto_awesome_outlined, selectedIcon: Icons.auto_awesome, label: 'For you', group: 'Discover', onPhoneBar: false),
    const ShellDestination(icon: Icons.favorite_border, selectedIcon: Icons.favorite, label: 'Saved', group: 'My activity'),
    ShellDestination(icon: Icons.chat_bubble_outline, selectedIcon: Icons.chat_bubble, label: 'Inquiries', group: 'My activity', badge: _unreadInquiries),
    const ShellDestination(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Profile', group: 'Account'),
    const ShellDestination(icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: 'Settings', group: 'Account', onPhoneBar: false),
  ];

  @override
  Widget build(BuildContext context) {
    return BoardMapShell(
      destinations: _destinations,
      selectedIndex: _nav,
      onSelect: _navigate,
      onLogout: _logout,
      onProfile: () => _navigate(5),
      onSettings: () => _navigate(6),
      searchController: _search,
      searchHint: 'Search "dorm", "bedspace", a barangay…',
      searchSuggestions: _quickSearches,
      onSearch: () {
        _runQuery();
        if (_nav != 0 && _nav != 1) _navigate(0);
      },
      onSearchChanged: _onQueryChanged,
      notifications: NotificationBell(onClosed: _loadUnreadInquiries),
      body: switch (_nav) {
        1 => RenterMapScreen(
            houses: _houses,
            savedHouses: _saved,
            searchQuery: _search.text,
            queryIds: _queryIds,
            onSelect: _showHouse,
            onToggleSaved: _toggleSaved,
          ),
        2 => RenterRecommendationsScreen(
            houses: _recommendations,
            onSelect: _showHouse,
            onEditPreferences: () => _navigate(0),
          ),
        3 => RenterSavedScreen(
            houses: _houses,
            savedNames: _saved,
            onToggleSaved: _toggleSaved,
            onSelect: _showHouse,
          ),
        4 => RenterInquiriesPage(onChanged: _loadUnreadInquiries),
        5 => const RenterProfileScreen(),
        6 => const BoardMapSettingsPage(),
        _ => _homeContent(),
      },
    );
  }

  Future<void> _logout() async {
    final confirmed = await confirmAction(
      context,
      title: 'Log out?',
      message: 'You can sign in again at any time.',
      confirmLabel: 'Log out',
    );
    if (confirmed && mounted) {
      BoardMapApi.instance.logout();
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  void _navigate(int index) {
    setState(() => _nav = index);
    if (index == 4) _loadUnreadInquiries();
  }

  void _refreshApiData() {
    setState(() {
      _apiLoading = true;
      _apiError = null;
    });
    _loadApiData();
  }

  int get _activeFilterCount => [
    _minPrice.text != '0' || _maxPrice.text != '999999',
    _roomType != 'Any room',
    _propertyType != _any,
    _barangay != _any,
    _gender != _any,
    _availableOnly,
  ].where((active) => active).length + _amenities.length;

  Widget _activeFilterChips() => Wrap(
    spacing: BmSpace.xs,
    runSpacing: BmSpace.xs,
    children: [
      if (_search.text.trim().isNotEmpty)
        InputChip(
          label: Text('“${_search.text.trim()}”'),
          onDeleted: () {
            _search.clear();
            _runQuery();
          },
        ),
      if (_minPrice.text != '0' || _maxPrice.text != '999999')
        InputChip(
          label: Text('₱${_minPrice.text} – ₱${_maxPrice.text}'),
          onDeleted: () => setState(() {
            _minPrice.text = '0';
            _maxPrice.text = '999999';
          }),
        ),
      if (_roomType != 'Any room') InputChip(label: Text(_roomType), onDeleted: () => setState(() => _roomType = 'Any room')),
      if (_propertyType != _any) InputChip(label: Text(_propertyType), onDeleted: () => setState(() => _propertyType = _any)),
      if (_barangay != _any) InputChip(label: Text('Brgy. $_barangay'), onDeleted: () => setState(() => _barangay = _any)),
      if (_gender != _any) InputChip(label: Text(_gender), onDeleted: () => setState(() => _gender = _any)),
      if (_availableOnly) InputChip(label: const Text('Available now'), onDeleted: () => setState(() => _availableOnly = false)),
      for (final amenity in _amenities)
        InputChip(label: Text(amenity), onDeleted: () => setState(() => _amenities.remove(amenity))),
      TextButton(onPressed: _resetFilters, child: const Text('Clear all')),
    ],
  );

  Widget _homeContent() {
    final theme = Theme.of(context);
    final phone = BmBreakpoints.isPhone(context);
    final results = _filtered;
    final searching = _search.text.trim().isNotEmpty;
    return PageBody(
      onRefresh: () async => _refreshApiData(),
      children: [
        _searchBand(phone),
        const SizedBox(height: BmSpace.md),
        _filterBar(phone),
        if (_hasActiveFilters) ...[
          const SizedBox(height: BmSpace.sm),
          _activeFilterChips(),
        ],
        if (!searching && _recommendations.isNotEmpty && !_apiLoading) ...[
          const SizedBox(height: BmSpace.lg),
          SectionHeader(
            title: 'Recommended for you',
            subtitle: 'Ranked by our matching model from current listings',
            icon: Icons.auto_awesome_outlined,
            action: TextButton(onPressed: () => _navigate(2), child: const Text('See all')),
          ),
          const SizedBox(height: BmSpace.sm),
          SizedBox(
            height: 420, // fits one full listing card
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _recommendations.take(8).length,
              separatorBuilder: (_, _) => const SizedBox(width: BmSpace.md),
              itemBuilder: (_, i) {
                final h = _recommendations[i];
                return SizedBox(
                  width: 300,
                  child: ListingCard(
                    house: h,
                    saved: _saved.contains(boardingHouseFavoriteKey(h)),
                    onSave: () => _toggleSaved(boardingHouseFavoriteKey(h)),
                    onView: () => _showHouse(h),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: BmSpace.lg),
        SectionHeader(
          title: searching ? 'Results for “${_search.text.trim()}”' : 'All boarding houses',
          subtitle: _querying ? 'Searching…' : '${results.length} ${results.length == 1 ? 'place' : 'places'} in Cabadbaran City',
          action: Row(mainAxisSize: MainAxisSize.min, children: [
            if (!phone) Text('Sort', style: theme.textTheme.labelMedium),
            const SizedBox(width: BmSpace.xs),
            DropdownButton<String>(
              value: _homeSort,
              underline: const SizedBox.shrink(),
              borderRadius: BmRadius.control,
              items: const ['Best match', 'Recently added', 'Price: low to high', 'Price: high to low', 'Most rooms available']
                  .map((value) => DropdownMenuItem(value: value, child: Text(value)))
                  .toList(),
              onChanged: (value) => setState(() => _homeSort = value ?? _homeSort),
            ),
          ]),
        ),
        if (_queryError != null) ...[
          const SizedBox(height: BmSpace.sm),
          InlineNotice(message: _queryError!, tone: BmTone.error),
        ],
        const SizedBox(height: BmSpace.md),
        if (results.isEmpty && (_apiLoading || _querying))
          const ListingGridSkeleton()
        else if (results.isEmpty && _apiError != null)
          ErrorState(title: 'Listings could not be loaded', message: _apiError!, onRetry: _refreshApiData)
        else if (results.isEmpty)
          EmptyState(
            icon: Icons.search_off,
            title: _houses.isEmpty ? 'No boarding houses yet' : 'No matches',
            message: _houses.isEmpty
                ? 'Approved boarding houses will appear here once owners publish them.'
                : searching
                ? 'Nothing matches “${_search.text.trim()}” with these filters. Try a broader word such as "room" or remove a filter.'
                : 'Try a wider budget, another room type, or fewer amenities.',
            action: _houses.isEmpty
                ? OutlinedButton.icon(onPressed: _refreshApiData, icon: const Icon(Icons.refresh), label: const Text('Refresh'))
                : FilledButton.tonal(onPressed: _resetFilters, child: const Text('Clear search and filters')),
          )
        else
          ResponsiveGrid(
            minItemWidth: 290,
            children: [
              for (final h in results)
                ListingCard(
                  house: h,
                  saved: _saved.contains(boardingHouseFavoriteKey(h)),
                  onSave: () => _toggleSaved(boardingHouseFavoriteKey(h)),
                  onView: () => _showHouse(h),
                ),
            ],
          ),
        const SizedBox(height: BmSpace.lg),
        _MapPreview(onTap: () => _navigate(1)),
      ],
    );
  }

  /// Prominent search area: the first thing a renter sees.
  Widget _searchBand(bool phone) {
    final name = (BoardMapApi.instance.user?['full_name'] as String? ?? '').split(' ').first;
    return Container(
      padding: EdgeInsets.all(phone ? BmSpace.md + 4 : BmSpace.xl),
      decoration: BoxDecoration(color: BmColors.primaryDark, borderRadius: BmRadius.card),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          name.isEmpty ? 'Find your next home in Cabadbaran City' : 'Hi $name, find your next home',
          style: TextStyle(color: Colors.white, fontSize: phone ? 22 : 28, fontWeight: FontWeight.w700, height: 1.25),
        ),
        const SizedBox(height: BmSpace.xs),
        const Text(
          'Compare approved boarding houses by price, room type, and location.',
          style: TextStyle(color: Color(0xFFC9D6E8), fontSize: 15, height: 1.4),
        ),
        const SizedBox(height: BmSpace.md),
        Flex(
          direction: phone ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: phone ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
          children: [
            Flexible(
              flex: phone ? 0 : 1,
              child: Theme(
                data: Theme.of(context).copyWith(brightness: Brightness.light),
                child: TextField(
                  controller: _search,
                  onChanged: _onQueryChanged,
                  onSubmitted: (_) => _runQuery(),
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(color: BmColors.text, fontSize: 16),
                  decoration: const InputDecoration(
                    hintText: 'Try "dorm", "bedspace", "private room", or a barangay',
                    hintStyle: TextStyle(color: BmColors.textMuted),
                    prefixIcon: Icon(Icons.search, color: BmColors.textSecondary),
                    fillColor: Colors.white,
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(BmRadius.md))),
                    focusedBorder: OutlineInputBorder(
                      borderSide: BorderSide(color: BmColors.secondary, width: 2),
                      borderRadius: BorderRadius.all(Radius.circular(BmRadius.md)),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: BmSpace.sm, height: BmSpace.sm),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: BmColors.secondary, foregroundColor: Colors.white),
                onPressed: _runQuery,
                icon: const Icon(Icons.search),
                label: const Text('Search'),
              ),
            ),
          ],
        ),
        const SizedBox(height: BmSpace.sm),
        Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
          for (final term in _quickSearches)
            _QuickSearch(
              label: term,
              onTap: () {
                _search.text = term;
                _runQuery();
              },
            ),
        ]),
      ]),
    );
  }

  Widget _filterBar(bool phone) {
    final count = _activeFilterCount;
    final filterButton = OutlinedButton.icon(
      onPressed: phone ? _openFilterSheet : () => setState(() => _filtersOpen = !_filtersOpen),
      icon: Badge(isLabelVisible: count > 0, label: Text('$count'), child: const Icon(Icons.tune)),
      label: Text(phone || !_filtersOpen ? 'Filters' : 'Hide filters'),
    );
    final matchButton = FilledButton.icon(
      onPressed: _apiLoading ? null : _findMatches,
      icon: const Icon(Icons.auto_awesome),
      label: const Text('Find my best matches'),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
        filterButton,
        FilterChip(
          label: const Text('Available now'),
          selected: _availableOnly,
          onSelected: (value) => setState(() => _availableOnly = value),
        ),
        matchButton,
      ]),
      if (!phone)
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: _filtersOpen
              ? Padding(
                  padding: const EdgeInsets.only(top: BmSpace.sm),
                  child: SurfaceCard(padding: const EdgeInsets.all(BmSpace.md + 4), child: _filtersForm()),
                )
              : const SizedBox(width: double.infinity),
        ),
    ]);
  }

  Future<void> _openFilterSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .85,
        maxChildSize: .95,
        builder: (_, controller) => Column(children: [
          Expanded(
            child: ListView(controller: controller, padding: const EdgeInsets.fromLTRB(BmSpace.md, 0, BmSpace.md, BmSpace.md), children: [
              Text('Filters', style: Theme.of(sheetContext).textTheme.titleLarge),
              const SizedBox(height: BmSpace.md),
              // Rebuild both the sheet and the page when a filter changes.
              _filtersForm(onChanged: () => setSheetState(() {})),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.xs, BmSpace.md, BmSpace.md),
              child: Row(children: [
                TextButton(onPressed: () {
                  _resetFilters();
                  setSheetState(() {});
                }, child: const Text('Clear all')),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text('Show ${_filtered.length} ${_filtered.length == 1 ? 'place' : 'places'}'),
                ),
              ]),
            ),
          ),
        ]),
      ),
    ),
  );

  Widget _dropdownField(String label, String value, List<String> options, ValueChanged<String> onChanged, VoidCallback? also) =>
      DropdownButtonFormField<String>(
        initialValue: options.contains(value) ? value : options.first,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [for (final option in options) DropdownMenuItem(value: option, child: Text(option, overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          setState(() => onChanged(v ?? options.first));
          also?.call();
        },
      );

  /// The full set of structured filters, shared by the desktop panel and the phone sheet.
  Widget _filtersForm({VoidCallback? onChanged}) {
    final theme = Theme.of(context);
    void changed() {
      setState(() {});
      onChanged?.call();
    }
    final propertyTypes = [_any, ..._distinct([...?_options?.propertyTypes, ..._houses.map((h) => h.propertyType)])];
    final barangays = [_any, ..._distinct(_houses.map((h) => h.barangay))];
    final genders = [_any, ..._distinct([...?_options?.genderPolicies, ..._houses.map((h) => h.genderPolicy)])];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ResponsiveGrid(minItemWidth: 220, maxColumns: 3, spacing: BmSpace.sm, children: [
        Row(children: [
          Expanded(child: TextField(
            controller: _minPrice,
            onChanged: (_) => changed(),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Min ₱ / month'),
          )),
          const SizedBox(width: BmSpace.xs),
          Expanded(child: TextField(
            controller: _maxPrice,
            onChanged: (_) => changed(),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Max ₱ / month'),
          )),
        ]),
        _dropdownField('Room type', _roomType, ['Any room', ..._availableRoomTypes], (v) => _roomType = v, onChanged),
        _dropdownField('Property type', _propertyType, propertyTypes, (v) => _propertyType = v, onChanged),
        _dropdownField('Barangay', _barangay, barangays, (v) => _barangay = v, onChanged),
        _dropdownField('Gender policy', _gender, genders, (v) => _gender = v, onChanged),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Only places with vacancies'),
          value: _availableOnly,
          onChanged: (value) {
            setState(() => _availableOnly = value);
            onChanged?.call();
          },
        ),
      ]),
      if (!_priceRangeValid)
        Padding(
          padding: const EdgeInsets.only(top: BmSpace.xs),
          child: Text('The minimum price must not be higher than the maximum.', style: TextStyle(color: theme.colorScheme.error)),
        ),
      if (_availableAmenities.isNotEmpty) ...[
        const SizedBox(height: BmSpace.md),
        Text('Amenities', style: theme.textTheme.titleSmall),
        const SizedBox(height: BmSpace.xs),
        Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
          for (final amenity in _availableAmenities)
            FilterChip(
              label: Text(amenity),
              selected: _amenities.contains(amenity),
              onSelected: (selected) {
                setState(() => selected ? _amenities.add(amenity) : _amenities.remove(amenity));
                onChanged?.call();
              },
            ),
        ]),
      ],
      const SizedBox(height: BmSpace.sm),
      Text('To filter by distance from you or a landmark, use Explore map.', style: theme.textTheme.bodySmall),
    ]);
  }

  void _resetFilters() {
    setState(() {
      _search.clear();
      _minPrice.text = '0';
      _maxPrice.text = '999999';
      _roomType = 'Any room';
      _propertyType = _any;
      _barangay = _any;
      _gender = _any;
      _availableOnly = false;
      _amenities.clear();
    });
    _runQuery();
  }

  Future<void> _findMatches() async {
    final minimum = parsePriceInput(_minPrice.text, fallback: 0);
    final maximum = parsePriceInput(_maxPrice.text, fallback: 999999);
    if (minimum > maximum) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Minimum price must not exceed maximum price.')),
      );
      return;
    }
    setState(() => _apiLoading = true);
    try {
      final rows = await BoardMapApi.instance.getRecommendations(
        minPrice: minimum,
        maxPrice: maximum,
        roomType: _roomType,
        location: _barangay == _any ? _location : _barangay,
        amenities: _amenities.toList(),
        genderPolicy: _gender == _any ? null : _gender,
        propertyType: _propertyType == _any ? null : _propertyType,
      );
      if (!mounted) return;
      setState(() {
        _recommendations
          ..clear()
          ..addAll(rows.map(BoardingHouse.fromJson));
        _apiLoading = false;
        _apiError = null;
        _nav = 2;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _apiLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _toggleSaved(String name) async {
    final matches = _houses.where((house) => boardingHouseFavoriteKey(house) == name);
    if (matches.isEmpty || matches.first.id == null) return;
    final house = matches.first;
    final wasSaved = _saved.contains(name);
    setState(() {
      wasSaved ? _saved.remove(name) : _saved.add(name);
    });
    try {
      await BoardMapApi.instance.toggleFavorite(house.id!, saved: wasSaved);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        wasSaved ? _saved.add(name) : _saved.remove(name);
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  void _showHouse(BoardingHouse h) {
    final key = boardingHouseFavoriteKey(h);
    showListingDetails(
      context,
      h,
      saved: _saved.contains(key),
      onToggleSaved: () => _toggleSaved(key),
      onOpenInquiry: (id) async {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You already have an open inquiry for this boarding house. Opening it now.')),
        );
        await InquiryThreadScreen.open(context, id);
        _loadUnreadInquiries();
      },
    );
  }
}

class _MapPreview extends StatelessWidget {
  const _MapPreview({required this.onTap});
  final VoidCallback onTap;

  Widget _text(ThemeData theme) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
    Text('See places on the map', style: theme.textTheme.titleMedium),
    const SizedBox(height: 2),
    Text('Check exact locations, switch to satellite view, and find the places closest to you.',
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
  ]);
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Flex(
        direction: BmBreakpoints.isPhone(context) ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: BmBreakpoints.isPhone(context) ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(BmRadius.md)),
            child: Icon(Icons.map_outlined, size: 28, color: theme.colorScheme.onSecondaryContainer),
          ),
          const SizedBox(width: BmSpace.md, height: BmSpace.sm),
          // Expanded only in the horizontal layout; the phone column has unbounded height.
          if (BmBreakpoints.isPhone(context)) _text(theme) else Expanded(child: _text(theme)),
          const SizedBox(width: BmSpace.md, height: BmSpace.sm),
          FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.map_outlined), label: const Text('Open map')),
        ],
      ),
    );
  }
}

/// Suggested search shown on the dark search band.
class _QuickSearch extends StatelessWidget {
  const _QuickSearch({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Search for $label',
    child: Material(
      color: const Color(0x1FFFFFFF),
      shape: const StadiumBorder(side: BorderSide(color: Color(0x4DFFFFFF))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
        ),
      ),
    ),
  );
}
