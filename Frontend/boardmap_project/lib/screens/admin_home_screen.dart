import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import '../services/api_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/boarding_house_image.dart';
import '../widgets/ui.dart';
import 'admin_listing_review.dart';
import 'issue_reports_screen.dart';
import 'login_screen.dart';
import 'portal_feature_screens.dart';

const _pageSize = 10;

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  // Navigation: 0 Overview, 1 Listings, 2 Accounts, 3 Reports, 4 Activity log, 5 Settings.
  int _nav = 0;
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _listings = [];
  List<Map<String, dynamic>> _activity = [];
  String _listingStatusFilter = 'All';
  String _accountFilter = 'renter';
  int _listingPage = 0;
  int _accountPage = 0;
  final _search = TextEditingController();
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = _summary == null;
      _refreshing = _summary != null;
      _error = null;
    });
    try {
      final values = await Future.wait([
        BoardMapApi.instance.getAdminSummary(),
        BoardMapApi.instance.getAdminUsers(),
        BoardMapApi.instance.getAdminListings(),
        BoardMapApi.instance.getAdminActivity(pageSize: 5),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _summary = values[0] as Map<String, dynamic>;
        _users = values[1] as List<Map<String, dynamic>>;
        _listings = values[2] as List<Map<String, dynamic>>;
        _activity = ((values[3] as Map<String, dynamic>)['items'] as List).cast<Map<String, dynamic>>();
        _loading = false;
        _refreshing = false;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _review(Map<String, dynamic> listing) async {
    final changed = await showAdminListingReview(context, listing);
    if (changed && mounted) await _load();
  }

  Future<void> _logout() async {
    final confirmed = await confirmAction(context, title: 'Log out?', message: 'You can sign in again at any time.', confirmLabel: 'Log out');
    if (!confirmed || !mounted) return;
    BoardMapApi.instance.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  int _num(String key) => (_summary?[key] as num?)?.toInt() ?? 0;

  int get _reviewQueue => _num('pending_listings') + _num('listings_with_pending_changes');

  Future<void> _navigate(int index) async {
    // Reports and the activity log are full screens with their own filters.
    if (index == 3 || index == 4) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => index == 3 ? const AdminIssueReportsScreen() : const AdminActivityScreen(),
      ));
      if (mounted) _load();
      return;
    }
    setState(() {
      _nav = index;
      _search.clear();
    });
  }

  void _openListings(String filter) => setState(() {
    _nav = 1;
    _listingStatusFilter = filter;
    _listingPage = 0;
  });

  @override
  Widget build(BuildContext context) => BoardMapShell(
    destinations: [
      const ShellDestination(icon: Icons.space_dashboard_outlined, selectedIcon: Icons.space_dashboard, label: 'Overview', group: 'Monitor'),
      ShellDestination(icon: Icons.home_work_outlined, selectedIcon: Icons.home_work, label: 'Listings', group: 'Manage', badge: _reviewQueue),
      const ShellDestination(icon: Icons.group_outlined, selectedIcon: Icons.group, label: 'Accounts', group: 'Manage'),
      ShellDestination(icon: Icons.flag_outlined, selectedIcon: Icons.flag, label: 'Reports', group: 'Manage', badge: _num('pending_reports')),
      const ShellDestination(icon: Icons.history, selectedIcon: Icons.history, label: 'Activity log', group: 'Monitor', onPhoneBar: false),
      const ShellDestination(icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: 'Settings', group: 'Account', onPhoneBar: false),
    ],
    selectedIndex: _nav,
    onSelect: _navigate,
    onLogout: _logout,
    onSettings: () => _navigate(5),
    searchController: _nav == 1 || _nav == 2 ? _search : null,
    searchHint: _nav == 1 ? 'Search listings by name, owner, or address' : 'Search accounts by name or email',
    onSearch: () => setState(() {}),
    onSearchChanged: (_) => setState(() {
      _listingPage = 0;
      _accountPage = 0;
    }),
    notifications: NotificationBell(onClosed: _load),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null && _summary == null
        ? ErrorState(title: 'The dashboard could not be loaded', message: _error!, onRetry: _load)
        : switch (_nav) {
            1 => _listingsPage(),
            2 => _accountsPage(),
            5 => const BoardMapSettingsPage(),
            _ => _overview(),
          },
  );

  Widget _refreshButton() => OutlinedButton.icon(
    onPressed: _refreshing ? null : _load,
    icon: _refreshing ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
    label: const Text('Refresh'),
  );

  // ------------------------------------------------------------------ overview

  Widget _overview() => PageBody(
    onRefresh: _load,
    children: [
      if (_error != null) ...[
        InlineNotice(message: 'Some data could not be refreshed. $_error', tone: BmTone.error),
        const SizedBox(height: BmSpace.md),
      ],
      PageHeader(
        title: 'Overview',
        subtitle: 'Live totals from the BoardMap database.',
        actions: [_refreshButton()],
      ),
      const SizedBox(height: BmSpace.lg),
      ResponsiveGrid(minItemWidth: 220, children: [
        StatCard(icon: Icons.group_outlined, label: 'Accounts', value: '${_num('users')}',
            caption: '${_num('renters')} renters · ${_num('owners')} owners', onTap: () => _navigate(2)),
        StatCard(icon: Icons.verified_outlined, label: 'Approved listings', value: '${_num('active_listings')}',
            caption: '${_num('listings')} listings in total', tone: BmTone.success, onTap: () => _openListings('Approved')),
        StatCard(icon: Icons.pending_actions_outlined, label: 'Waiting for review', value: '$_reviewQueue',
            caption: '${_num('pending_listings')} new · ${_num('listings_with_pending_changes')} with changes',
            tone: _reviewQueue > 0 ? BmTone.warning : BmTone.neutral, onTap: () => _openListings(_num('pending_listings') > 0 ? 'Pending' : 'Changes pending')),
        StatCard(icon: Icons.flag_outlined, label: 'Open reports', value: '${_num('pending_reports')}',
            caption: 'Reports awaiting review', tone: _num('pending_reports') > 0 ? BmTone.error : BmTone.neutral, onTap: () => _navigate(3)),
      ]),
      const SizedBox(height: BmSpace.lg),
      LayoutBuilder(builder: (context, c) {
        final attention = _attentionPanel();
        final activity = _activityPanel();
        if (c.maxWidth < 900) return Column(children: [attention, const SizedBox(height: BmSpace.lg), activity]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: attention),
          const SizedBox(width: BmSpace.lg),
          Expanded(child: activity),
        ]);
      }),
      const SizedBox(height: BmSpace.lg),
      ResponsiveGrid(minItemWidth: 200, children: [
        StatCard(icon: Icons.person_outline, label: 'Owners with listings', value: '${_num('owners_with_listings')}', tone: BmTone.neutral),
        StatCard(icon: Icons.chat_bubble_outline, label: 'Inquiries sent', value: '${_num('inquiries')}', tone: BmTone.neutral),
        StatCard(icon: Icons.block, label: 'Suspended listings', value: '${_num('suspended_listings')}', tone: BmTone.neutral,
            onTap: () => _openListings('Suspended')),
        StatCard(icon: Icons.report_outlined, label: 'Listings needing changes', value: '${_num('rejected_listings')}', tone: BmTone.neutral,
            onTap: () => _openListings('Rejected')),
      ]),
    ],
  );

  Widget _attentionPanel() {
    final items = <(IconData, String, int, VoidCallback)>[
      (Icons.home_work_outlined, 'New listings to review', _num('pending_listings'), () => _openListings('Pending')),
      (Icons.edit_note, 'Listing changes to review', _num('listings_with_pending_changes'), () => _openListings('Changes pending')),
      (Icons.flag_outlined, 'Issue reports to review', _num('pending_reports'), () => _navigate(3)),
    ];
    final open = items.where((i) => i.$3 > 0).toList();
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionHeader(title: 'Needs attention', icon: Icons.notifications_active_outlined),
        const SizedBox(height: BmSpace.sm),
        if (open.isEmpty)
          const EmptyState(compact: true, icon: Icons.task_alt, title: 'Everything is up to date', message: 'No listings or reports are waiting for review.')
        else
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: item.$4,
              leading: Icon(item.$1),
              title: Text(item.$2),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                StatusBadge(label: '${item.$3}', tone: item.$3 > 0 ? BmTone.warning : BmTone.neutral),
                const Icon(Icons.chevron_right),
              ]),
            ),
      ]),
    );
  }

  Widget _activityPanel() => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Recent activity',
          icon: Icons.history,
          action: TextButton(onPressed: () => _navigate(4), child: const Text('View log')),
        ),
        const SizedBox(height: BmSpace.sm),
        if (_activity.isEmpty)
          const EmptyState(compact: true, icon: Icons.history, title: 'No activity yet', message: 'Administrator decisions will be listed here.')
        else
          for (final event in _activity)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: Text('${event['action']} · ${event['target_label']}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${event['actor_name']}${event['previous_value'] == null ? '' : ' · ${event['previous_value']} → ${event['new_value']}'} · ${_activityDate(event['created_at'])}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
    ),
  );

  String _activityDate(Object? value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    if (date == null) return '';
    return '${formatShortDate(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------------------ listings

  bool _hasChanges(Map<String, dynamic> listing) =>
      listing['has_pending_changes'] == true ||
      ((listing['images'] as List?) ?? const []).any((image) => image is Map && image['approved'] == false);

  bool _statusMatches(Map<String, dynamic> listing, String filter) {
    if (filter == 'All') return true;
    if (filter == 'Changes pending') return _hasChanges(listing);
    final rawStatus = listing['status'] as String? ?? 'Pending';
    return (rawStatus == 'Active' ? 'Approved' : rawStatus) == filter;
  }

  List<Map<String, dynamic>> get _visibleListings => _listings
      .where((listing) => _statusMatches(listing, _listingStatusFilter) && _listingMatchesSearch(listing))
      .toList();

  int _listingCountFor(String status) => _listings.where((listing) => _statusMatches(listing, status)).length;

  bool _listingMatchesSearch(Map<String, dynamic> listing) {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    return [listing['name'], listing['location'], listing['barangay'], listing['owner_name'], listing['status']]
        .whereType<Object>()
        .any((value) => value.toString().toLowerCase().contains(query));
  }

  List<String> _flags(BoardingHouse house) => [
    if (!house.hasCoordinates) 'No map pin',
    if (house.imageUrls.isEmpty && house.images.isEmpty) 'No photos',
    if (house.possibleDuplicateIds.isNotEmpty) 'Possible duplicate',
  ];

  Widget _listingsPage() {
    final rows = _visibleListings;
    final pages = (rows.length / _pageSize).ceil().clamp(1, 9999);
    final page = _listingPage.clamp(0, pages - 1);
    final visible = rows.skip(page * _pageSize).take(_pageSize).toList();
    final phone = BmBreakpoints.isPhone(context);
    return PageBody(
      onRefresh: _load,
      children: [
        PageHeader(
          title: 'Listings',
          subtitle: 'Review new listings and owner changes. Open a listing to see every detail before deciding.',
          actions: [_refreshButton()],
        ),
        const SizedBox(height: BmSpace.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final status in const ['All', 'Pending', 'Changes pending', 'Approved', 'Rejected', 'Suspended', 'Unavailable', 'Draft'])
              Padding(
                padding: const EdgeInsets.only(right: BmSpace.xs),
                child: ChoiceChip(
                  label: Text('${status == 'Unavailable' ? 'Paused by owner' : status == 'Rejected' ? 'Needs changes' : status} (${_listingCountFor(status)})'),
                  selected: _listingStatusFilter == status,
                  onSelected: (_) => setState(() {
                    _listingStatusFilter = status;
                    _listingPage = 0;
                  }),
                ),
              ),
          ]),
        ),
        const SizedBox(height: BmSpace.md),
        if (rows.isEmpty)
          const SurfaceCard(child: EmptyState(compact: true, icon: Icons.search_off, title: 'No listings match', message: 'Try another status or clear the search.'))
        else if (phone)
          for (final listing in visible) Padding(padding: const EdgeInsets.only(bottom: BmSpace.sm), child: _listingCard(listing))
        else
          SurfaceCard(padding: EdgeInsets.zero, child: _listingTable(visible)),
        if (rows.length > _pageSize) _pager(page, pages, rows.length, (p) => setState(() => _listingPage = p)),
      ],
    );
  }

  DataRow _listingRow(Map<String, dynamic> raw) {
    final house = BoardingHouse.fromJson(raw);
    final flags = _flags(house);
    return DataRow(
      onSelectChanged: (_) => _review(raw),
      cells: [
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
          BoardingHouseImage(house: house, width: 44, height: 44, borderRadius: BorderRadius.circular(BmRadius.sm)),
          const SizedBox(width: BmSpace.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(house.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(house.barangay.isEmpty ? house.location : 'Brgy. ${house.barangay}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ])),
        DataCell(Text(house.ownerName ?? '—')),
        DataCell(Text('${house.priceLabel}/mo')),
        DataCell(Wrap(spacing: 4, runSpacing: 4, children: [
          StatusBadge.listing(house.status, dense: true),
          if (_hasChanges(raw)) const StatusBadge(label: 'Changes', tone: BmTone.warning, icon: Icons.edit_note, dense: true),
        ])),
        DataCell(flags.isEmpty
            ? const StatusBadge(label: 'OK', tone: BmTone.success, icon: Icons.check, dense: true)
            : Text(flags.join(', '), style: TextStyle(color: Theme.of(context).colorScheme.tertiary, fontWeight: FontWeight.w500))),
        DataCell(FilledButton.tonal(onPressed: () => _review(raw), child: const Text('Review'))),
      ],
    );
  }

  Widget _listingTable(List<Map<String, dynamic>> rows) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: constraints.maxWidth),
        child: DataTable(
          showCheckboxColumn: false,
          columnSpacing: BmSpace.lg,
          columns: const [
            DataColumn(label: Text('Boarding house')),
            DataColumn(label: Text('Owner')),
            DataColumn(label: Text('Price')),
            DataColumn(label: Text('Status')),
            DataColumn(label: Text('Checks')),
            DataColumn(label: Text('Action')),
          ],
          rows: [for (final raw in rows) _listingRow(raw)],
        ),
      ),
    ),
  );

  Widget _listingCard(Map<String, dynamic> raw) {
    final house = BoardingHouse.fromJson(raw);
    final flags = _flags(house);
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _review(raw),
        child: Padding(
          padding: const EdgeInsets.all(BmSpace.sm),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            BoardingHouseImage(house: house, width: 64, height: 64, borderRadius: BorderRadius.circular(BmRadius.sm)),
            const SizedBox(width: BmSpace.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(house.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                Text('${house.ownerName ?? 'Owner'} · ${house.priceLabel}/mo', style: theme.textTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  StatusBadge.listing(house.status, dense: true),
                  if (_hasChanges(raw)) const StatusBadge(label: 'Changes', tone: BmTone.warning, icon: Icons.edit_note, dense: true),
                  for (final flag in flags) StatusBadge(label: flag, tone: BmTone.neutral, icon: Icons.warning_amber_rounded, dense: true),
                ]),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }

  Widget _pager(int page, int pages, int total, ValueChanged<int> onPage) => Padding(
    padding: const EdgeInsets.only(top: BmSpace.sm),
    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
      Text('${page * _pageSize + 1}–${((page + 1) * _pageSize).clamp(0, total)} of $total', style: Theme.of(context).textTheme.bodySmall),
      IconButton(tooltip: 'Previous page', onPressed: page == 0 ? null : () => onPage(page - 1), icon: const Icon(Icons.chevron_left)),
      IconButton(tooltip: 'Next page', onPressed: page >= pages - 1 ? null : () => onPage(page + 1), icon: const Icon(Icons.chevron_right)),
    ]),
  );

  // ------------------------------------------------------------------ accounts

  List<Map<String, dynamic>> get _filteredUsers => _users
      .where((account) => _accountRole(account['role'] as String?) == _accountFilter)
      .where((account) {
        final query = _search.text.trim().toLowerCase();
        if (query.isEmpty) return true;
        return [account['full_name'], account['email'], account['username'], account['contact_number'], account['role']]
            .whereType<Object>()
            .any((value) => value.toString().toLowerCase().contains(query));
      })
      .toList();

  StatusBadge _roleBadge(Map<String, dynamic> account) {
    final role = _accountRole(account['role'] as String?);
    return StatusBadge(
      label: _accountLabel(role),
      tone: BmTone.primary,
      icon: switch (role) {
        'owner' => Icons.home_work_outlined,
        'admin' => Icons.admin_panel_settings_outlined,
        _ => Icons.person_outline,
      },
      dense: true,
    );
  }

  Widget _accountsPage() {
    final rows = _filteredUsers;
    final pages = (rows.length / _pageSize).ceil().clamp(1, 9999);
    final page = _accountPage.clamp(0, pages - 1);
    final visible = rows.skip(page * _pageSize).take(_pageSize).toList();
    final phone = BmBreakpoints.isPhone(context);
    return PageBody(
      onRefresh: _load,
      children: [
        const PageHeader(title: 'Accounts', subtitle: 'Registered renters, owners, and administrators. Account types cannot be changed here.'),
        const SizedBox(height: BmSpace.md),
        if (_summary != null && _num('owners') != _accountCount('owner')) ...[
          const InlineNotice(
            tone: BmTone.warning,
            message: 'The owner total and the account list differ. Refresh; if it persists, check account roles in the database before removing any account.',
          ),
          const SizedBox(height: BmSpace.md),
        ],
        Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
          for (final type in const ['renter', 'owner', 'admin', 'unknown'])
            ChoiceChip(
              label: Text('${_accountLabel(type)} (${_accountCount(type)})'),
              selected: _accountFilter == type,
              onSelected: (_) => setState(() {
                _accountFilter = type;
                _accountPage = 0;
              }),
            ),
        ]),
        const SizedBox(height: BmSpace.md),
        if (rows.isEmpty)
          SurfaceCard(child: EmptyState(compact: true, icon: Icons.person_search_outlined, title: 'No ${_accountLabel(_accountFilter).toLowerCase()} found'))
        else if (phone)
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  title: Text(visible[i]['full_name'] as String? ?? 'Account'),
                  subtitle: Text(visible[i]['email'] as String? ?? ''),
                  trailing: _roleBadge(visible[i]),
                ),
              ],
            ]),
          )
        else
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: DataTable(columns: const [
                    DataColumn(label: Text('Name')),
                    DataColumn(label: Text('Email')),
                    DataColumn(label: Text('Contact number')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Joined')),
                  ], rows: [
                    for (final account in visible)
                      DataRow(cells: [
                        DataCell(Text(account['full_name'] as String? ?? 'Account', style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text(account['email'] as String? ?? '')),
                        DataCell(Text((account['contact_number'] as String?)?.trim().isNotEmpty == true ? account['contact_number'] as String : '—')),
                        DataCell(_roleBadge(account)),
                        DataCell(Text(formatShortDate(DateTime.tryParse('${account['created_at']}')?.toLocal()))),
                      ]),
                  ]),
                ),
              ),
            ),
          ),
        if (rows.length > _pageSize) _pager(page, pages, rows.length, (p) => setState(() => _accountPage = p)),
      ],
    );
  }

  String _accountRole(String? role) => switch (role?.trim().toLowerCase()) {
    'owner' || 'property owner' || 'property_owner' => 'owner',
    'admin' || 'administrator' => 'admin',
    'renter' => 'renter',
    _ => 'unknown',
  };

  String _accountLabel(String role) => switch (role) {
    'owner' => 'Owners',
    'admin' => 'Administrators',
    'renter' => 'Renters',
    _ => 'Other',
  };

  int _accountCount(String role) => _users.where((account) => _accountRole(account['role'] as String?) == role).length;
}
