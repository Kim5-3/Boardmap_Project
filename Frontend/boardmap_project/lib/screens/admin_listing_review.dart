import 'package:flutter/material.dart';

import '../models/boarding_house.dart';
import '../services/api_service.dart';
import '../widgets/listing_details.dart';

const _fieldLabels = {
  'name': 'Name',
  'location': 'Address',
  'description': 'Description',
  'rules': 'Rule notes',
  'curfew_details': 'Curfew',
  'gender_policy': 'Gender policy',
  'deposit_terms': 'Payment terms',
  'property_type': 'Property type',
  'management_type': 'Management',
  'barangay': 'Barangay',
  'landmark': 'Landmark',
  'contact_person': 'Contact person',
  'contact_number': 'Contact number',
  'contact_email': 'Contact email',
  'latitude': 'Latitude',
  'longitude': 'Longitude',
};

/// Shows what an owner changed on a live listing, next to the approved value.
class PendingChangesView extends StatelessWidget {
  const PendingChangesView({super.key, required this.raw});
  final Map<String, dynamic> raw;

  String _value(Object? value) {
    if (value == null) return '—';
    final text = '$value'.trim();
    return text.isEmpty ? '—' : text;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pending = (raw['pending_changes'] as Map<String, dynamic>?) ?? const {};
    final newPhotos = ((raw['images'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((image) => image['approved'] == false)
        .toList();
    Widget row(String label, String before, String after) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text('Approved: $before', style: TextStyle(color: colors.onSurfaceVariant, decoration: TextDecoration.lineThrough)),
        Text('Proposed: $after', style: TextStyle(color: colors.primary, fontWeight: FontWeight.w600)),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final entry in pending.entries)
        if (_fieldLabels.containsKey(entry.key))
          row(_fieldLabels[entry.key]!, _value(raw[entry.key]), _value(entry.value))
        else if (entry.key == 'rooms')
          row(
            'Room types',
            ((raw['rooms'] as List?) ?? const []).map((r) => '${r['room_type']} (${r['total_units'] ?? '?'} total)').join(', '),
            ((entry.value as List?) ?? const []).map((r) => '${r['room_type']} (${r['total_units'] ?? '?'} total)').join(', '),
          )
        else if (entry.key == 'features')
          for (final category in ((entry.value as Map?) ?? const {}).entries)
            row(
              'Facilities: ${category.key}',
              (((raw['features'] as Map?)?[category.key] as List?) ?? const []).map((f) => f['value']).join(', '),
              ((category.value as List?) ?? const []).map((f) => [f['value'], if ((f['details'] ?? '').toString().isNotEmpty) '(${f['details']})'].join(' ')).join(', '),
            )
        else
          row(entry.key, _value(raw[entry.key]), _value(entry.value)),
      if (newPhotos.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('New or replaced photos (${newPhotos.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final image in newPhotos)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                BoardMapApi.urlFor(image['url'] as String).toString(),
                width: 140,
                height: 100,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(width: 140, height: 100, child: Center(child: Text('Unavailable'))),
              ),
            ),
        ]),
      ],
    ]);
  }
}

Future<String?> _askReason(BuildContext context, String title, {required bool required, String hint = ''}) async {
  final controller = TextEditingController();
  String? error;
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: controller,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: required ? 'Reason for the owner *' : 'Reason for the owner (optional)',
              hintText: hint,
              errorText: error,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (required && controller.text.trim().isEmpty) {
                setDialogState(() => error = 'Explain what the owner should correct.');
                return;
              }
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return result;
}

/// Full review of one listing; returns true when the administrator changed something.
Future<bool> showAdminListingReview(BuildContext context, Map<String, dynamic> raw) async {
  var changed = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      var current = raw;
      var busy = false;
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final house = BoardingHouse.fromJson(current);
          final colors = Theme.of(dialogContext).colorScheme;
          final id = house.id!;

          Future<void> act(Future<Map<String, dynamic>> Function() action, String done) async {
            setDialogState(() => busy = true);
            try {
              current = await action();
              changed = true;
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(done)));
              }
            } catch (error) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(error.toString())));
              }
            } finally {
              if (dialogContext.mounted) setDialogState(() => busy = false);
            }
          }

          Future<void> setStatus(String status) async {
            String? reason;
            if (status == 'Rejected' || status == 'Suspended') {
              reason = await _askReason(dialogContext, status == 'Rejected' ? 'Why is this listing not approved?' : 'Why is this listing suspended?',
                  required: status == 'Rejected', hint: 'Example: Please pin the exact building and add room photos.');
              if (reason == null) return;
            }
            await act(() => BoardMapApi.instance.updateAdminListingStatus(id, status, reason: reason), 'Listing marked $status. The owner was notified.');
          }

          final hasChanges = house.hasPendingChanges || house.images.any((image) => !image.approved);
          final warnings = [
            ...house.completeness,
            if (house.possibleDuplicateIds.isNotEmpty)
              'Possible duplicate of listing #${house.possibleDuplicateIds.join(', #')} (same name or within 15 m). Check before approving.',
          ];
          return Dialog(
            clipBehavior: Clip.antiAlias,
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820, maxHeight: 920),
              child: Column(children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        color: colors.surfaceContainerHighest,
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Status: ${house.status}${hasChanges ? ' · changes pending review' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          Text('Owner: ${house.ownerName ?? 'Unknown'} · Submitted ${formatShortDate(house.createdAt)}'),
                          if (house.rejectionReason != null) Text('Last reason given: ${house.rejectionReason}'),
                          for (final warning in warnings)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Icon(Icons.warning_amber_rounded, size: 18, color: colors.tertiary),
                                const SizedBox(width: 6),
                                Expanded(child: Text(warning)),
                              ]),
                            ),
                        ]),
                      ),
                      if (hasChanges)
                        Card(
                          margin: const EdgeInsets.all(16),
                          color: colors.tertiaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Text('Changes waiting for review', style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              const Text('Renters still see the approved version below until you approve these changes.'),
                              const SizedBox(height: 8),
                              PendingChangesView(raw: current),
                              const SizedBox(height: 12),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                FilledButton.icon(
                                  onPressed: busy ? null : () => act(() => BoardMapApi.instance.approveListingChanges(id), 'Changes approved and published.'),
                                  icon: const Icon(Icons.check),
                                  label: const Text('Approve changes'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () async {
                                          final reason = await _askReason(dialogContext, 'Reject these changes?', required: true);
                                          if (reason != null) {
                                            await act(() => BoardMapApi.instance.rejectListingChanges(id, reason), 'Changes rejected. The approved version stays live.');
                                          }
                                        },
                                  icon: const Icon(Icons.close),
                                  label: const Text('Reject changes'),
                                ),
                              ]),
                            ]),
                          ),
                        ),
                      ListingDetailsView(house: house, showStatus: false),
                    ]),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                    TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
                    if (house.status != 'Approved')
                      FilledButton.icon(
                        onPressed: busy ? null : () => setStatus('Approved'),
                        icon: const Icon(Icons.verified_outlined),
                        label: Text(house.status == 'Suspended' ? 'Lift suspension' : 'Approve listing'),
                      ),
                    if (house.status == 'Pending' || house.status == 'Draft')
                      OutlinedButton.icon(onPressed: busy ? null : () => setStatus('Rejected'), icon: const Icon(Icons.undo), label: const Text('Request changes')),
                    if (house.status == 'Approved' || house.status == 'Unavailable')
                      OutlinedButton.icon(onPressed: busy ? null : () => setStatus('Suspended'), icon: const Icon(Icons.block), label: const Text('Suspend')),
                    if (house.status == 'Rejected' || house.status == 'Suspended')
                      OutlinedButton(onPressed: busy ? null : () => setStatus('Pending'), child: const Text('Return to pending review')),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
    },
  );
  return changed;
}
