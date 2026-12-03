import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../widgets/ui.dart';
import '../theme_controller.dart';
import '../widgets/change_password_card.dart';
import '../widgets/profile_photo_editor.dart';

class OwnerAnalyticsPage extends StatelessWidget {
  const OwnerAnalyticsPage({
    super.key,
    required this.listingCount,
    required this.roomCount,
    required this.inquiryCount,
  });
  final int listingCount, roomCount, inquiryCount;

  @override
  Widget build(BuildContext context) => PageBody(children: [
    const PageHeader(title: 'Analytics', subtitle: 'Totals calculated from your listings and inquiries.'),
    const SizedBox(height: 24),
    ResponsiveGrid(minItemWidth: 220, children: [
      StatCard(icon: Icons.home_work_outlined, label: 'Total listings', value: '$listingCount'),
      StatCard(icon: Icons.bed_outlined, label: 'Rooms and beds available', value: '$roomCount', tone: BmTone.success,
          caption: 'In approved listings'),
      StatCard(icon: Icons.mail_outline, label: 'Open inquiries', value: '$inquiryCount', tone: BmTone.info,
          caption: 'New, responded, or accepted'),
    ]),
    const SizedBox(height: 16),
    const InlineNotice(
      message: 'Listing view counts are not recorded yet, so no views chart is shown. The numbers above come from your saved data.',
    ),
  ]);
}

class OwnerProfilePage extends StatefulWidget {
  const OwnerProfilePage({super.key});
  @override
  State<OwnerProfilePage> createState() => _OwnerProfilePageState();
}

class _OwnerProfilePageState extends State<OwnerProfilePage> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _contact = TextEditingController();
  @override
  void initState() {
    super.initState();
    _name.text = BoardMapApi.instance.user?['full_name'] as String? ?? '';
    _email.text = BoardMapApi.instance.user?['email'] as String? ?? '';
    _contact.text =
        BoardMapApi.instance.user?['contact_number'] as String? ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _contact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        'Owner Profile',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 16),
      Card(
        child: ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(
            BoardMapApi.instance.user?['full_name'] as String? ??
                'BoardMap account',
          ),
          subtitle: Text(
            '${BoardMapApi.instance.user?['role'] ?? 'Account'} · ${BoardMapApi.instance.user?['email'] ?? ''}',
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: ProfilePhotoEditor()),
              const SizedBox(height: 12),
              Text(
                'Account type: ${accountTypeLabel(BoardMapApi.instance.user?['role'] as String?)}',
              ),
              Text(
                'Member since: ${memberSinceLabel()}',
              ),
              const SizedBox(height: 10),
              const Row(
                children: [
                  Expanded(
                    child: Text(
                      'Owner account',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              for (final item in <(String, TextEditingController)>[
                ('Full name', _name),
                ('Email address', _email),
                ('Contact number', _contact),
              ]) ...[
                TextField(
                  controller: item.$2,
                  decoration: InputDecoration(
                    labelText: item.$1,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () async {
                    try {
                      await BoardMapApi.instance.updateMe(
                        fullName: _name.text.trim(),
                        email: _email.text.trim(),
                        contactNumber: _contact.text.trim(),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Profile updated.')),
                        );
                      }
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(error.toString())),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save profile'),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class BoardMapSettingsPage extends StatelessWidget {
  const BoardMapSettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final theme = BoardMapThemeController.instance;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Settings',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Card(
          elevation: 0,
          child: Column(
            children: [
              const ListTile(
                title: Text(
                  'Appearance',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text('This choice is saved on this device.'),
              ),
              AnimatedBuilder(
                animation: theme,
                builder: (context, _) => RadioGroup<ThemeMode>(
                  groupValue: theme.mode,
                  onChanged: (value) {
                    if (value != null) theme.setMode(value);
                  },
                  child: Column(
                    children: [
                      for (final option in const <(ThemeMode, String, String)>[
                        (
                          ThemeMode.system,
                          'Use device setting',
                          'Follow your device appearance.',
                        ),
                        (
                          ThemeMode.light,
                          'Light mode',
                          'Use a light background.',
                        ),
                        (ThemeMode.dark, 'Dark mode', 'Use a dark background.'),
                      ])
                        RadioListTile<ThemeMode>(
                          value: option.$1,
                          title: Text(option.$2),
                          subtitle: Text(option.$3),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Account photo',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 10),
                Center(child: ProfilePhotoEditor()),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.notifications_outlined),
            title: Text('Notifications'),
            subtitle: Text(
              'Listing reviews, inquiries, and replies appear under the bell icon at the top of the screen. '
              'BoardMap does not send email or push notifications yet.',
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.privacy_tip_outlined),
            title: Text('Privacy and security'),
            subtitle: Text(
              'Your account uses a protected sign-in session. Sign out when using a shared device.',
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.help_outline),
            title: Text('Help and support'),
            subtitle: Text(
              'For assistance, contact the BoardMap project team through your course adviser.',
            ),
          ),
        ),
        const SizedBox(height: 12),
        const ChangePasswordCard(),
      ],
    );
  }
}
