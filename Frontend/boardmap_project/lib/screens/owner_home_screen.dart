import 'dart:async';

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/boarding_house_image.dart';
import '../widgets/listing_details.dart';
import '../widgets/ui.dart';
import 'inquiry_screens.dart';
import 'issue_reports_screen.dart' show IssueNotificationsScreen, NotificationBell;
import 'listing_form_screen.dart';
import 'portal_feature_screens.dart';
import 'login_screen.dart';

/// Owner-facing label for a listing status, always derived from the server value.
String ownerStatusLabel(BoardingHouse listing) => switch (listing.status) {
  'Approved' => 'Approved',
  'Pending' => 'Pending review',
  'Rejected' => 'Needs changes',
  'Unavailable' => 'Paused',
  'Suspended' => 'Suspended',
  'Draft' => 'Draft',
  final other => other,
};

class OwnerHomeScreen extends StatefulWidget {
  const OwnerHomeScreen({super.key, this.initialNav = 0});

  /// Tab to open first (0 Dashboard, 1 Listings, 2 Inquiries, 3 Notifications, 4 Profile,
  /// 5 Analytics, 6 Settings).
  final int initialNav;
  @override
  State<OwnerHomeScreen> createState() => _OwnerHomeScreenState();
}

class _OwnerHomeScreenState extends State<OwnerHomeScreen> {
  ColorScheme get _colors => Theme.of(context).colorScheme;
  late int _nav = widget.initialNav;
  int? _inquiryHouseFilter;
  final _search = TextEditingController();
  final List<BoardingHouse> _listings = [];
  bool _apiLoading = true;
  bool _refreshing = false;
  String? _apiError;
  DateTime? _lastRefreshed;
  final List<Map<String, dynamic>> _inquiries = [];
  bool _inquiriesLoading = true;
  String? _inquiriesError;
  Timer? _autoRefresh;
  final _bellKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _refreshAll();
    // Keep statuses current while the dashboard stays open (e.g. an admin approves meanwhile).
    _autoRefresh = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && !_refreshing) _refreshAll(quiet: true);
    });
  }

  Future<void> _refreshAll({bool quiet = false}) async {
    if (!quiet) setState(() => _refreshing = true);
    await Future.wait([_loadApiListings(), _loadApiInquiries()]);
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _loadApiListings() async {
    try {
      final rows = await BoardMapApi.instance.getOwnerHouses();
      if (!mounted) return;
      setState(() {
        _listings
          ..clear()
          ..addAll(rows.map(BoardingHouse.fromJson));
        _apiLoading = false;
        _apiError = null;
        _lastRefreshed = DateTime.now();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _apiLoading = false;
        _apiError = error.toString();
      });
    }
  }

  Future<void> _loadApiInquiries() async {
    try {
      final rows = await BoardMapApi.instance.getOwnerInquiries();
      if (!mounted) return;
      setState(() {
        _inquiries
          ..clear()
          ..addAll(rows);
        _inquiriesLoading = false;
        _inquiriesError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _inquiriesLoading = false;
          _inquiriesError = 'Could not load inquiries. Check the API connection and retry.';
        });
      }
    }
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _navigate(int index) {
    setState(() {
      _nav = index;
      if (index != 2) _inquiryHouseFilter = null;
    });
    // Every visit to a tab shows the latest server state.
    _refreshAll(quiet: true);
  }

  int get _unreadInquiries => _listings.fold<int>(0, (t, l) => t + (l.unreadInquiries ?? 0));

  List<ShellDestination> get _destinations => [
    const ShellDestination(icon: Icons.dashboard_outlined, selectedIcon: Icons.dashboard, label: 'Dashboard', group: 'Overview'),
    const ShellDestination(icon: Icons.home_work_outlined, selectedIcon: Icons.home_work, label: 'My listings', group: 'Properties'),
    ShellDestination(icon: Icons.mail_outline, selectedIcon: Icons.mail, label: 'Inquiries', group: 'Properties', badge: _unreadInquiries),
    const ShellDestination(icon: Icons.notifications_none, selectedIcon: Icons.notifications, label: 'Notifications', group: 'Properties'),
    const ShellDestination(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Profile', group: 'Account'),
    const ShellDestination(icon: Icons.insights_outlined, selectedIcon: Icons.insights, label: 'Analytics', group: 'Overview', onPhoneBar: false),
    const ShellDestination(icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: 'Settings', group: 'Account', onPhoneBar: false),
  ];

  @override
  Widget build(BuildContext context) {
    // Sidebar order groups related pages; indexes stay stable for navigation.
    return BoardMapShell(
      destinations: _destinations,
      selectedIndex: _nav,
      onSelect: _navigate,
      onLogout: _logout,
      onProfile: () => _navigate(4),
      onSettings: () => _navigate(6),
      searchController: _nav == 1 ? _search : null,
      searchHint: 'Search your listings',
      onSearch: () => setState(() {}),
      onSearchChanged: (_) => setState(() {}),
      notifications: NotificationBell(key: _bellKey, onClosed: _refreshAll),
      body: switch (_nav) {
        1 => _listingsPage(),
        2 => OwnerInquiriesPage(
            key: ValueKey('inquiries-$_inquiryHouseFilter'),
            initialHouseId: _inquiryHouseFilter,
            onChanged: () => _refreshAll(quiet: true),
          ),
        3 => const IssueNotificationsScreen(embedded: true),
        4 => const OwnerProfilePage(),
        5 => OwnerAnalyticsPage(
            listingCount: _listings.length,
            roomCount: _publicListings.fold<int>(0, (total, listing) => total + listing.availableRooms),
            inquiryCount: _inquiries.where((item) => const {'open', 'answered', 'accepted'}.contains(item['status'])).length,
          ),
        6 => const BoardMapSettingsPage(),
        _ => _dashboard(),
      },
    );
  }

  Widget _refreshRow() => Row(
    children: [
      if (_lastRefreshed != null)
        Text('Updated ${TimeOfDay.fromDateTime(_lastRefreshed!).format(context)}', style: Theme.of(context).textTheme.bodySmall),
      const Spacer(),
      TextButton.icon(
        onPressed: _refreshing ? null : _refreshAll,
        icon: _refreshing
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.refresh, size: 18),
        label: const Text('Refresh'),
      ),
    ],
  );

  List<BoardingHouse> get _needsAttention => _listings
      .where((l) => l.status == 'Rejected' || l.status == 'Suspended' || l.status == 'Draft' || l.hasPendingChanges)
      .toList();

  Widget _dashboard() {
    final name = (BoardMapApi.instance.user?['full_name'] as String? ?? '').split(' ').first;
    final pending = _countStatus('Pending');
    return PageBody(
      onRefresh: _refreshAll,
      children: [
        if (_apiError != null) ...[
          InlineNotice(
            message: 'Your dashboard could not be refreshed. $_apiError',
            tone: BmTone.error,
            action: TextButton(onPressed: _refreshAll, child: const Text('Retry')),
          ),
          const SizedBox(height: BmSpace.md),
        ],
        PageHeader(
          title: name.isEmpty ? 'Owner dashboard' : 'Welcome back, $name',
          subtitle: 'Manage your boarding houses, availability, and renter inquiries.',
          actions: [FilledButton.icon(onPressed: _addListing, icon: const Icon(Icons.add), label: const Text('Add boarding house'))],
        ),
        const SizedBox(height: BmSpace.xs),
        _refreshRow(),
        const SizedBox(height: BmSpace.sm),
        if (_apiLoading)
          const ResponsiveGrid(minItemWidth: 220, children: [
            SkeletonBox(height: 96, radius: BmRadius.lg), SkeletonBox(height: 96, radius: BmRadius.lg),
            SkeletonBox(height: 96, radius: BmRadius.lg), SkeletonBox(height: 96, radius: BmRadius.lg),
          ])
        else
          ResponsiveGrid(minItemWidth: 220, children: [
            StatCard(icon: Icons.home_work_outlined, label: 'Listings', value: '${_listings.length}',
                caption: '${_publicListings.length} visible to renters', onTap: () => _navigate(1)),
            StatCard(icon: Icons.schedule, label: 'Pending review', value: '$pending',
                caption: 'Waiting for an administrator', tone: pending > 0 ? BmTone.warning : BmTone.neutral),
            StatCard(icon: Icons.bed_outlined, label: 'Vacancies', value: '${_publicListings.fold<int>(0, (t, l) => t + l.availableRooms)}',
                caption: 'Rooms and beds open now', tone: BmTone.success),
            StatCard(icon: Icons.mark_email_unread_outlined, label: 'Unread inquiries', value: '$_unreadInquiries',
                caption: _inquiriesError ?? 'Across all listings', tone: _unreadInquiries > 0 ? BmTone.error : BmTone.neutral,
                onTap: () => _navigate(2)),
          ]),
        if (_needsAttention.isNotEmpty) ...[
          const SizedBox(height: BmSpace.lg),
          SurfaceCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SectionHeader(title: 'Needs your attention', icon: Icons.priority_high),
              const SizedBox(height: BmSpace.xs),
              for (final l in _needsAttention.take(4))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: BoardingHouseImage(house: l, width: 48, height: 48, borderRadius: BorderRadius.circular(BmRadius.sm)),
                  title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(switch (l.status) {
                    'Draft' => 'Not submitted yet — finish it and submit for review.',
                    'Rejected' => 'Needs changes: ${l.rejectionReason ?? 'see admin feedback'}',
                    'Suspended' => 'Suspended: ${l.rejectionReason ?? 'contact BoardMap support'}',
                    _ => 'Your latest changes are waiting for administrator review.',
                  }, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: TextButton(onPressed: () => _editListing(l), child: Text(l.status == 'Draft' ? 'Continue' : 'Open')),
                ),
            ]),
          ),
        ],
        const SizedBox(height: BmSpace.lg),
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final listings = _listingTable(limit: 4);
          final inquiries = _recentInquiries();
          if (!wide) return Column(children: [listings, const SizedBox(height: BmSpace.lg), inquiries]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: listings),
            const SizedBox(width: BmSpace.lg),
            Expanded(flex: 2, child: inquiries),
          ]);
        }),
      ],
    );
  }

  List<BoardingHouse> get _publicListings => _listings.where((listing) => listing.status == 'Approved').toList();

  int _countStatus(String status) => _listings.where((item) => item.status == status).length;

  List<BoardingHouse> get _filteredOwnerListings {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _listings;
    return _listings.where((listing) => [
      listing.name,
      listing.location,
      listing.barangay,
      ownerStatusLabel(listing),
      ...listing.displayRoomTypes,
    ].any((value) => value.toLowerCase().contains(query))).toList();
  }

  Widget _statusChip(BoardingHouse l) => StatusBadge.listing(l.status);

  Widget _listingTable({int? limit}) {
    final rows = _filteredOwnerListings;
    final visible = limit == null ? rows : rows.take(limit).toList();
    return SurfaceCard(
      padding: const EdgeInsets.all(BmSpace.md + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: limit == null ? 'All listings' : 'Your listings',
            subtitle: '${_listings.length} ${_listings.length == 1 ? 'property' : 'properties'}',
            action: limit != null && rows.length > limit
                ? TextButton(onPressed: () => _navigate(1), child: Text('View all ${rows.length}'))
                : null,
          ),
          const SizedBox(height: BmSpace.sm),
          if (_apiLoading)
            const Padding(padding: EdgeInsets.all(BmSpace.lg), child: Center(child: CircularProgressIndicator()))
          else if (_listings.isEmpty)
            EmptyState(
              compact: true,
              icon: Icons.add_home_outlined,
              title: 'No listings yet',
              message: 'Add your first boarding house. It takes about 10 minutes and you can save a draft anytime.',
              action: FilledButton.icon(onPressed: _addListing, icon: const Icon(Icons.add), label: const Text('Add boarding house')),
            )
          else if (rows.isEmpty)
            EmptyState(
              compact: true,
              icon: Icons.search_off,
              title: 'No listings match “${_search.text.trim()}”',
              action: TextButton(onPressed: () => setState(_search.clear), child: const Text('Clear search')),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _listingRow(visible[i]),
            ],
        ],
      ),
    );
  }

  Widget _listingRow(BoardingHouse l) {
    final unread = l.unreadInquiries ?? 0;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final theme = Theme.of(context);
    final feedback = (l.status == 'Rejected' || l.status == 'Suspended') && l.rejectionReason != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BmSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BoardingHouseImage(house: l, width: narrow ? 72 : 96, height: narrow ? 72 : 80, borderRadius: BorderRadius.circular(BmRadius.md)),
          const SizedBox(width: BmSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  _statusChip(l),
                  if (l.hasPendingChanges) const StatusBadge(label: 'Changes in review', tone: BmTone.warning, icon: Icons.edit_note),
                  if (unread > 0)
                    InkWell(
                      borderRadius: BorderRadius.circular(BmRadius.pill),
                      onTap: () => _openInquiriesFor(l),
                      child: StatusBadge(label: '$unread new ${unread == 1 ? 'inquiry' : 'inquiries'}', tone: BmTone.error, icon: Icons.mark_email_unread_outlined),
                    ),
                ]),
                const SizedBox(height: 6),
                Text(
                  [l.barangay.isEmpty ? l.location : 'Brgy. ${l.barangay}', '${l.priceLabel}/mo', l.availabilityLabel].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                if (feedback)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: InlineNotice(
                      tone: BmTone.error,
                      message: '${l.status == 'Suspended' ? 'Suspended' : 'Admin feedback'}: ${l.rejectionReason}',
                    ),
                  ),
                if (!feedback && l.completeness.isNotEmpty && l.status != 'Draft')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Tip: ${l.completeness.first}', style: theme.textTheme.bodySmall),
                  ),
                if (!narrow)
                  Padding(
                    padding: const EdgeInsets.only(top: BmSpace.xs),
                    child: Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
                      OutlinedButton.icon(onPressed: () => _editListing(l), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
                      OutlinedButton.icon(onPressed: () => _updateAvailability(l), icon: const Icon(Icons.event_available_outlined, size: 18), label: const Text('Availability')),
                    ]),
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More actions for ${l.name}',
            onSelected: (value) => _onListingAction(l, value),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit listing'))),
              const PopupMenuItem(value: 'availability', child: ListTile(leading: Icon(Icons.event_available_outlined), title: Text('Update availability'))),
              const PopupMenuItem(value: 'preview', child: ListTile(leading: Icon(Icons.visibility_outlined), title: Text('Preview as renter'))),
              const PopupMenuItem(value: 'inquiries', child: ListTile(leading: Icon(Icons.mail_outline), title: Text('View inquiries'))),
              if (l.status == 'Draft' || l.status == 'Rejected')
                const PopupMenuItem(value: 'submit', child: ListTile(leading: Icon(Icons.send_outlined), title: Text('Submit for review'))),
              if (l.status == 'Approved')
                const PopupMenuItem(value: 'pause', child: ListTile(leading: Icon(Icons.pause_circle_outline), title: Text('Pause listing'))),
              if (l.status == 'Unavailable')
                const PopupMenuItem(value: 'resume', child: ListTile(leading: Icon(Icons.play_circle_outline), title: Text('Resume listing'))),
              const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Delete'))),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onListingAction(BoardingHouse l, String action) async {
    switch (action) {
      case 'edit':
        await _editListing(l);
      case 'availability':
        await _updateAvailability(l);
      case 'preview':
        await _preview(l);
      case 'inquiries':
        _openInquiriesFor(l);
      case 'submit':
        await _setStatus(l, 'Pending', 'Submitted for review.');
      case 'pause':
        await _confirmPause(l);
      case 'resume':
        await _setStatus(l, 'Approved', '${l.name} is visible to renters again.');
      case 'delete':
        await _confirmDelete(l);
    }
  }

  void _openInquiriesFor(BoardingHouse l) => setState(() {
    _inquiryHouseFilter = l.id;
    _nav = 2;
  });

  Future<void> _preview(BoardingHouse l) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 860),
        child: Column(children: [
          Expanded(child: SingleChildScrollView(child: ListingDetailsView(
            house: l,
            showStatus: true,
            header: l.hasPendingChanges
                ? Container(
                    width: double.infinity,
                    color: _colors.tertiaryContainer,
                    padding: const EdgeInsets.all(12),
                    child: Text('Renters currently see this approved version. Your pending changes appear after review.',
                        style: TextStyle(color: _colors.onTertiaryContainer)),
                  )
                : null,
          ))),
          Align(alignment: Alignment.centerRight, child: Padding(
            padding: const EdgeInsets.all(8),
            child: TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
          )),
        ]),
      ),
    ),
  );

  Widget _recentInquiries() => SurfaceCard(
    padding: const EdgeInsets.all(BmSpace.md + 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Recent inquiries',
          action: TextButton(onPressed: () => _navigate(2), child: const Text('View all')),
        ),
        const SizedBox(height: BmSpace.sm),
        if (_inquiriesLoading)
          const Padding(padding: EdgeInsets.all(BmSpace.md), child: Center(child: CircularProgressIndicator()))
        else if (_inquiriesError != null)
          InlineNotice(message: _inquiriesError!, tone: BmTone.error, action: TextButton(onPressed: _loadApiInquiries, child: const Text('Retry')))
        else if (_inquiries.isEmpty)
          const EmptyState(
            compact: true,
            icon: Icons.mail_outline,
            title: 'No inquiries yet',
            message: 'Questions from renters about your approved listings will appear here.',
          )
        else
          for (final inquiry in _inquiries.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: BmSpace.xs),
              child: InquiryCard(
                inquiry: inquiry,
                forOwner: true,
                onOpen: () async {
                  await InquiryThreadScreen.open(context, (inquiry['id'] as num).toInt());
                  _refreshAll(quiet: true);
                },
              ),
            ),
      ],
    ),
  );

  Widget _listingsPage() => PageBody(
    onRefresh: _refreshAll,
    children: [
      PageHeader(
        title: 'My listings',
        subtitle: 'Edit details, update availability, and track approval for each property.',
        actions: [FilledButton.icon(onPressed: _addListing, icon: const Icon(Icons.add), label: const Text('Add boarding house'))],
      ),
      const SizedBox(height: BmSpace.xs),
      _refreshRow(),
      const SizedBox(height: BmSpace.sm),
      if (_apiError != null) ...[
        InlineNotice(message: 'Could not load your listings. $_apiError', tone: BmTone.error,
            action: TextButton(onPressed: _refreshAll, child: const Text('Retry'))),
        const SizedBox(height: BmSpace.md),
      ],
      _listingTable(),
    ],
  );

  Future<void> _addListing() async {
    await ListingFormScreen.open(context);
    if (mounted) _refreshAll();
  }

  Future<void> _editListing(BoardingHouse l) async {
    if (l.id == null) return;
    await ListingFormScreen.open(context, houseId: l.id);
    if (mounted) _refreshAll();
  }

  /// Quick availability update for each room type; applies immediately without review.
  Future<void> _updateAvailability(BoardingHouse l) async {
    if (l.id == null) return;
    final controllers = {for (final room in l.rooms) room.id!: TextEditingController(text: '${room.availableUnits}')};
    final legacy = TextEditingController(text: '${l.availableRooms}');
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Availability · ${l.name}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('How many are vacant right now? This updates immediately and does not need review.'),
                  const SizedBox(height: 12),
                  if (l.rooms.isEmpty)
                    TextField(controller: legacy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Available rooms', border: OutlineInputBorder()))
                  else
                    for (final room in l.rooms)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextField(
                          controller: controllers[room.id],
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: '${room.roomType}: available ${room.isBed ? 'beds' : 'rooms'}',
                            helperText: room.totalUnits == null ? null : 'Out of ${room.totalUnits}',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                  if (error != null) Text(error!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final rooms = <Map<String, Object?>>[];
                  for (final room in l.rooms) {
                    final value = int.tryParse(controllers[room.id]!.text.trim());
                    if (value == null || value < 0) throw ApiException('${room.roomType}: enter a whole number.');
                    rooms.add({'id': room.id, 'available_units': value});
                  }
                  final legacyValue = l.rooms.isEmpty ? int.tryParse(legacy.text.trim()) : null;
                  if (l.rooms.isEmpty && (legacyValue == null || legacyValue < 0)) throw const ApiException('Enter a whole number.');
                  await BoardMapApi.instance.updateAvailability(l.id!, rooms, availableRooms: legacyValue);
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on ApiException catch (e) {
                  setDialogState(() => error = e.message);
                }
              },
              child: const Text('Save and confirm'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    legacy.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Availability updated and confirmed.')));
      _refreshAll(quiet: true);
    }
  }

  Future<void> _setStatus(BoardingHouse l, String status, String success) async {
    if (l.id == null) return;
    try {
      await BoardMapApi.instance.updateOwnerListingStatus(l.id!, status);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success)));
    } catch (error) {
      if (!mounted) return;
      final message = error.toString();
      final incomplete = message.startsWith('Complete these');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(message),
        action: incomplete ? SnackBarAction(label: 'Edit', onPressed: () => _editListing(l)) : null,
      ));
    }
    _refreshAll(quiet: true);
  }

  Future<void> _confirmPause(BoardingHouse l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Pause ${l.name}?'),
        content: const Text('Renters will not see it until you resume it. You can resume it any time without a new review.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Pause')),
        ],
      ),
    );
    if (ok == true) await _setStatus(l, 'Unavailable', '${l.name} is paused.');
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You can sign in again at any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Log out')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    BoardMapApi.instance.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _confirmDelete(BoardingHouse l) async {
    final inquiries = l.openInquiries ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete listing?'),
        content: Text(
          'Permanently remove "${l.name}", its photos, and its inquiry history?'
          '${inquiries > 0 ? '\n\nIt has $inquiries open ${inquiries == 1 ? 'inquiry' : 'inquiries'}. Consider pausing it instead.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          if (l.status == 'Approved')
            TextButton(onPressed: () {
              Navigator.pop(ctx, false);
              _setStatus(l, 'Unavailable', '${l.name} is paused.');
            }, child: const Text('Pause instead')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error, foregroundColor: Theme.of(ctx).colorScheme.onError),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || l.id == null) return;
    try {
      await BoardMapApi.instance.deleteHouse(l.id!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${l.name} was deleted.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
    _refreshAll(quiet: true);
  }
}

class ExpandedIfWide extends StatelessWidget {
  const ExpandedIfWide({super.key, required this.wide, required this.child});
  final bool wide;
  final Widget child;
  @override
  Widget build(BuildContext context) => wide
      ? Expanded(child: child)
      : SizedBox(width: double.infinity, child: child);
}
