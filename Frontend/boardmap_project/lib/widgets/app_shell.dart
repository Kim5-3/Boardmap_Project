import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../services/api_service.dart';
import '../theme_controller.dart';

/// One navigation entry in the app shell.
class ShellDestination {
  const ShellDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.group,
    this.badge = 0,
    this.onPhoneBar = true,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Sidebar group heading; consecutive entries with the same group are listed together.
  final String? group;
  final int badge;

  /// Shown in the phone bottom bar (max 5). Other entries live in the drawer.
  final bool onPhoneBar;
}

ImageProvider? _accountPhoto() {
  final path = BoardMapApi.instance.user?['profile_photo_url'] as String?;
  return path == null ? null : NetworkImage(BoardMapApi.urlFor(path).toString());
}

String _initials() {
  final name = (BoardMapApi.instance.user?['full_name'] as String? ?? '').trim();
  final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

String _roleLabel() => switch (BoardMapApi.instance.user?['role']) {
  'owner' => 'Property owner',
  'admin' => 'Administrator',
  'renter' => 'Renter',
  _ => 'Account',
};

/// Responsive scaffold shared by the renter, owner, and administrator portals.
///
/// * Desktop (>= 1100px): navy sidebar with grouped navigation and account footer.
/// * Tablet: compact navigation rail.
/// * Phone (< 700px): bottom navigation for primary items and a drawer for the rest.
///   Drawer-only pages show a back arrow instead of the bottom bar.
class BoardMapShell extends StatelessWidget {
  const BoardMapShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.body,
    required this.onLogout,
    this.onProfile,
    this.onSettings,
    this.searchController,
    this.searchHint = 'Search',
    this.onSearch,
    this.onSearchChanged,
    this.searchSuggestions = const [],
    this.notifications,
    this.phoneBackTo = 0,
  });

  final List<ShellDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget body;
  final VoidCallback onLogout;
  final VoidCallback? onProfile;
  final VoidCallback? onSettings;
  final TextEditingController? searchController;
  final String searchHint;
  final VoidCallback? onSearch;
  final ValueChanged<String>? onSearchChanged;
  final List<String> searchSuggestions;
  final Widget? notifications;

  /// Where the phone back arrow goes from a drawer-only page.
  final int phoneBackTo;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < BmBreakpoints.tablet) return _phone(context);
    final desktop = width >= BmBreakpoints.desktop;
    return Scaffold(
      body: Row(children: [
        if (desktop) _Sidebar(shell: this) else _rail(context),
        Expanded(
          child: Column(children: [
            _TopBar(shell: this, compact: !desktop),
            Expanded(child: body),
          ]),
        ),
      ]),
    );
  }

  Widget _rail(BuildContext context) => Container(
    decoration: BoxDecoration(border: Border(right: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
    child: SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height),
        child: IntrinsicHeight(
          child: NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: onSelect,
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.only(top: BmSpace.xs, bottom: BmSpace.md),
              // The logo has light lettering, so it sits on a navy tile on light surfaces.
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: BmColors.primaryDark, borderRadius: BorderRadius.circular(BmRadius.md)),
                child: Image.asset('lib/assets/images/cbr_boardmap_logo.png', width: 44, height: 44,
                    errorBuilder: (_, _, _) => const Icon(Icons.map_rounded, size: 32, color: Colors.white)),
              ),
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(top: BmSpace.md),
              child: IconButton(tooltip: 'Log out', onPressed: onLogout, icon: const Icon(Icons.logout)),
            ),
            destinations: [
              for (final d in destinations)
                NavigationRailDestination(
                  icon: Badge(isLabelVisible: d.badge > 0, label: Text('${d.badge}'), child: Icon(d.icon)),
                  selectedIcon: Badge(isLabelVisible: d.badge > 0, label: Text('${d.badge}'), child: Icon(d.selectedIcon)),
                  label: Text(d.label, textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _phone(BuildContext context) {
    final barIndexes = [for (var i = 0; i < destinations.length; i++) if (destinations[i].onPhoneBar) i].take(5).toList();
    final onBar = barIndexes.contains(selectedIndex);
    return Scaffold(
      appBar: _PhoneTopBar(shell: this, showBack: !onBar),
      drawer: onBar ? _PhoneDrawer(shell: this) : null,
      body: body,
      bottomNavigationBar: onBar
          ? NavigationBar(
              selectedIndex: barIndexes.indexOf(selectedIndex),
              onDestinationSelected: (i) => onSelect(barIndexes[i]),
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                for (final i in barIndexes)
                  NavigationDestination(
                    icon: Badge(isLabelVisible: destinations[i].badge > 0, label: Text('${destinations[i].badge}'), child: Icon(destinations[i].icon)),
                    selectedIcon: Badge(isLabelVisible: destinations[i].badge > 0, label: Text('${destinations[i].badge}'), child: Icon(destinations[i].selectedIcon)),
                    label: destinations[i].label,
                    tooltip: destinations[i].label,
                  ),
              ],
            )
          : null,
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.shell});
  final BoardMapShell shell;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    String? group;
    // Show entries grouped by section (in order of first appearance) while keeping
    // their navigation indexes, so headings never repeat.
    final groups = <String?>[];
    for (final d in shell.destinations) {
      if (!groups.contains(d.group)) groups.add(d.group);
    }
    final order = [
      for (final g in groups)
        for (var i = 0; i < shell.destinations.length; i++)
          if (shell.destinations[i].group == g) i,
    ];
    for (final i in order) {
      final d = shell.destinations[i];
      if (d.group != null && d.group != group) {
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.md, BmSpace.md, BmSpace.xs),
          child: Text(d.group!.toUpperCase(),
              style: const TextStyle(color: Color(0xFF8FA3BF), fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .8)),
        ));
      }
      group = d.group;
      items.add(_SidebarItem(destination: d, selected: i == shell.selectedIndex, onTap: () => shell.onSelect(i)));
    }
    return Container(
      width: 252,
      color: BmColors.primaryDark,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BmSpace.md, BmSpace.lg, BmSpace.md, BmSpace.sm),
            child: Row(children: [
              Image.asset('lib/assets/images/cbr_boardmap_logo.png', width: 44, height: 44,
                  errorBuilder: (_, _, _) => const Icon(Icons.map_rounded, color: Colors.white, size: 36)),
              const SizedBox(width: BmSpace.sm),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('BoardMap', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                  Text('Cabadbaran City', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0xFFB7C6DA), fontSize: 12)),
                ]),
              ),
            ]),
          ),
          Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: BmSpace.sm), children: items)),
          const Divider(color: Color(0xFF24415F), height: 1),
          Padding(
            padding: const EdgeInsets.all(BmSpace.sm),
            child: Row(children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: BmColors.secondary,
                backgroundImage: _accountPhoto(),
                child: _accountPhoto() == null
                    ? Text(_initials(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13))
                    : null,
              ),
              const SizedBox(width: BmSpace.sm),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(BoardMapApi.instance.user?['full_name'] as String? ?? 'Account',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                  Text(_roleLabel(), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFB7C6DA), fontSize: 12)),
                ]),
              ),
              IconButton(
                tooltip: 'Log out',
                onPressed: shell.onLogout,
                color: const Color(0xFFD6E1EE),
                icon: const Icon(Icons.logout),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({required this.destination, required this.selected, required this.onTap});
  final ShellDestination destination;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.destination;
    final selected = widget.selected;
    final background = selected
        ? const Color(0x24FFFFFF)
        : _hover
        ? const Color(0x14FFFFFF)
        : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Semantics(
        selected: selected,
        button: true,
        label: d.badge > 0 ? '${d.label}, ${d.badge} new' : d.label,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Material(
            color: background,
            borderRadius: BorderRadius.circular(BmRadius.sm),
            child: InkWell(
              borderRadius: BorderRadius.circular(BmRadius.sm),
              onTap: widget.onTap,
              child: Container(
                height: 44,
                padding: const EdgeInsets.only(right: BmSpace.sm),
                child: Row(children: [
                  // Active indicator bar.
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 3,
                    height: 22,
                    margin: const EdgeInsets.only(right: 11),
                    decoration: BoxDecoration(
                      color: selected ? BmColors.secondary : Colors.transparent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Icon(selected ? d.selectedIcon : d.icon, size: 20, color: selected ? Colors.white : const Color(0xFFB7C6DA)),
                  const SizedBox(width: BmSpace.sm),
                  Expanded(
                    child: Text(
                      d.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? Colors.white : const Color(0xFFD6E1EE),
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (d.badge > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: BmColors.error, borderRadius: BorderRadius.circular(BmRadius.pill)),
                      child: Text('${d.badge}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({required this.shell, this.showName = false});
  final BoardMapShell shell;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatar = CircleAvatar(
      radius: 17,
      backgroundColor: scheme.primary,
      backgroundImage: _accountPhoto(),
      child: _accountPhoto() == null
          ? Text(_initials(), style: TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.w700, fontSize: 13))
          : null,
    );
    return PopupMenuButton<String>(
      tooltip: 'Account menu',
      position: PopupMenuPosition.under,
      onSelected: (value) => switch (value) {
        'profile' => shell.onProfile?.call(),
        'settings' => shell.onSettings?.call(),
        'report' => Navigator.pushNamed(context, '/report'),
        _ => shell.onLogout(),
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(BoardMapApi.instance.user?['full_name'] as String? ?? 'Account',
                style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface)),
            Text(BoardMapApi.instance.user?['email'] as String? ?? '', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ]),
        ),
        const PopupMenuDivider(),
        if (shell.onProfile != null)
          const PopupMenuItem(value: 'profile', child: ListTile(leading: Icon(Icons.person_outline), title: Text('Profile'))),
        if (shell.onSettings != null)
          const PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Settings'))),
        if (BoardMapApi.instance.user?['role'] != 'admin')
          const PopupMenuItem(value: 'report', child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Report a problem'))),
        const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout), title: Text('Log out'))),
      ],
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          avatar,
          if (showName) ...[
            const SizedBox(width: BmSpace.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(BoardMapApi.instance.user?['full_name'] as String? ?? 'Account',
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
          const Icon(Icons.expand_more, size: 20),
        ]),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.shell, this.autofocus = false, this.onSubmitted});
  final BoardMapShell shell;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: shell.searchController,
    autofocus: autofocus,
    textInputAction: TextInputAction.search,
    onChanged: shell.onSearchChanged,
    onSubmitted: (_) {
      shell.onSearch?.call();
      onSubmitted?.call();
    },
    decoration: InputDecoration(
      hintText: shell.searchHint,
      prefixIcon: const Icon(Icons.search),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      isDense: true,
      suffixIcon: ValueListenableBuilder<TextEditingValue>(
        valueListenable: shell.searchController!,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close),
                onPressed: () {
                  shell.searchController!.clear();
                  shell.onSearchChanged?.call('');
                  shell.onSearch?.call();
                },
              ),
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.shell, required this.compact});
  final BoardMapShell shell;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: BmSpace.lg),
      decoration: BoxDecoration(color: scheme.surface, border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
      child: Row(children: [
        if (shell.searchController != null)
          Expanded(child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _SearchField(shell: shell)),
          ))
        else
          Expanded(child: Text(shell.destinations[shell.selectedIndex].label, style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(width: BmSpace.sm),
        const BoardMapThemeToggle(),
        ?shell.notifications,
        const SizedBox(width: BmSpace.xs),
        _AccountMenu(shell: shell, showName: !compact),
      ]),
    );
  }
}

class _PhoneTopBar extends StatelessWidget implements PreferredSizeWidget {
  const _PhoneTopBar({required this.shell, required this.showBack});
  final BoardMapShell shell;
  final bool showBack;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  Future<void> _openSearch(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(BmSpace.md, 0, BmSpace.md, MediaQuery.viewInsetsOf(sheetContext).bottom + BmSpace.lg),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Search boarding houses', style: Theme.of(sheetContext).textTheme.titleMedium),
        const SizedBox(height: BmSpace.sm),
        _SearchField(shell: shell, autofocus: true, onSubmitted: () => Navigator.pop(sheetContext)),
        if (shell.searchSuggestions.isNotEmpty) ...[
          const SizedBox(height: BmSpace.sm),
          Wrap(spacing: BmSpace.xs, runSpacing: BmSpace.xs, children: [
            for (final suggestion in shell.searchSuggestions)
              ActionChip(
                label: Text(suggestion),
                onPressed: () {
                  shell.searchController!.text = suggestion;
                  shell.onSearchChanged?.call(suggestion);
                  shell.onSearch?.call();
                  Navigator.pop(sheetContext);
                },
              ),
          ]),
        ],
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = shell.destinations[shell.selectedIndex].label;
    return AppBar(
      toolbarHeight: 60,
      leading: showBack
          ? IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: () => shell.onSelect(shell.phoneBackTo))
          : Builder(builder: (context) => IconButton(
              tooltip: 'Open menu',
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
            )),
      titleSpacing: 0,
      title: Text(title, overflow: TextOverflow.ellipsis),
      actions: [
        if (shell.searchController != null)
          IconButton(tooltip: 'Search', onPressed: () => _openSearch(context), icon: const Icon(Icons.search)),
        ?shell.notifications,
        _AccountMenu(shell: shell),
        const SizedBox(width: BmSpace.xxs),
      ],
    );
  }
}

class _PhoneDrawer extends StatelessWidget {
  const _PhoneDrawer({required this.shell});
  final BoardMapShell shell;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Drawer(
      child: SafeArea(
        child: Column(children: [
          Container(
            width: double.infinity,
            color: BmColors.primaryDark,
            padding: const EdgeInsets.all(BmSpace.md),
            child: Row(children: [
              Image.asset('lib/assets/images/cbr_boardmap_logo.png', width: 44, height: 44,
                  errorBuilder: (_, _, _) => const Icon(Icons.map_rounded, color: Colors.white)),
              const SizedBox(width: BmSpace.sm),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(BoardMapApi.instance.user?['full_name'] as String? ?? 'BoardMap',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(_roleLabel(), style: const TextStyle(color: Color(0xFFB7C6DA), fontSize: 13)),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(BmSpace.xs), children: [
              for (var i = 0; i < shell.destinations.length; i++)
                ListTile(
                  selected: i == shell.selectedIndex,
                  selectedTileColor: scheme.primaryContainer,
                  selectedColor: scheme.onPrimaryContainer,
                  leading: Icon(i == shell.selectedIndex ? shell.destinations[i].selectedIcon : shell.destinations[i].icon),
                  title: Text(shell.destinations[i].label),
                  trailing: shell.destinations[i].badge > 0
                      ? Badge(label: Text('${shell.destinations[i].badge}'))
                      : null,
                  onTap: () {
                    Navigator.pop(context);
                    shell.onSelect(i);
                  },
                ),
              const Divider(height: BmSpace.lg),
              ListTile(
                leading: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark appearance'),
                trailing: Switch(
                  value: Theme.of(context).brightness == Brightness.dark,
                  onChanged: (on) => BoardMapThemeController.instance.setMode(on ? ThemeMode.dark : ThemeMode.light),
                ),
              ),
              if (BoardMapApi.instance.user?['role'] != 'admin')
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('Report a problem'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(context, '/report');
                  },
                ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Log out'),
                onTap: () {
                  Navigator.pop(context);
                  shell.onLogout();
                },
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
