import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../models/boarding_house.dart';
import '../services/api_service.dart';
import '../widgets/boarding_house_image.dart';
import '../widgets/listing_details.dart';
import '../widgets/ui.dart';

const _statusFilters = <String, String>{
  'all': 'All statuses',
  'open': 'New',
  'answered': 'Responded',
  'accepted': 'Accepted',
  'declined': 'Declined',
  'closed': 'Closed',
  'cancelled': 'Cancelled',
};

bool _finished(String status) => status == 'closed' || status == 'declined' || status == 'cancelled';

String _dateTime(Object? value) {
  final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
  if (date == null) return '';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  return '${formatShortDate(date)}, $hour:${date.minute.toString().padLeft(2, '0')} ${date.hour < 12 ? 'AM' : 'PM'}';
}

/// Inquiry status badge: icon plus label, never color alone.
class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status, this.label);
  final String status;
  final String label;

  @override
  Widget build(BuildContext context) => switch (status) {
    'open' => StatusBadge(label: label, tone: BmTone.info, icon: Icons.fiber_new_outlined, dense: true),
    'answered' => StatusBadge(label: label, tone: BmTone.primary, icon: Icons.reply, dense: true),
    'accepted' => StatusBadge(label: label, tone: BmTone.success, icon: Icons.check_circle_outline, dense: true),
    'declined' => StatusBadge(label: label, tone: BmTone.error, icon: Icons.block, dense: true),
    _ => StatusBadge(label: label, tone: BmTone.neutral, icon: Icons.task_alt, dense: true),
  };
}

/// One inquiry, labelled with the specific boarding house and room type.
class InquiryCard extends StatelessWidget {
  const InquiryCard({super.key, required this.inquiry, required this.forOwner, required this.onOpen, this.actions});
  final Map<String, dynamic> inquiry;
  final bool forOwner;
  final VoidCallback onOpen;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unread = inquiry['unread'] == true;
    final thumbnail = inquiry['house_thumbnail_url'] as String?;
    final roomType = (inquiry['room_type'] as String?)?.trim() ?? '';
    final meta = [
      'Room: ${roomType.isEmpty ? 'not specified' : roomType}',
      if (forOwner) 'Renter: ${inquiry['renter_name'] ?? 'Renter'}',
      _dateTime(inquiry['created_at']),
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Unread accent bar.
            Container(width: 4, color: unread ? colors.secondary : Colors.transparent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(BmSpace.sm + 2),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(BmRadius.sm),
                    child: SizedBox(
                      width: 64,
                      height: 64,
                      child: thumbnail == null
                          ? const ListingImagePlaceholder()
                          : Image.network(BoardMapApi.urlFor(thumbnail).toString(), fit: BoxFit.cover, cacheWidth: 192,
                              errorBuilder: (_, _, _) => const ListingImagePlaceholder()),
                    ),
                  ),
                  const SizedBox(width: BmSpace.sm),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('BOARDING HOUSE', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: .6)),
                      Text(
                        inquiry['house_name'] as String? ?? 'Listing',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        _StatusPill(inquiry['status'] as String? ?? 'open', inquiry['status_label'] as String? ?? 'New'),
                        if (unread) StatusBadge(label: forOwner ? 'Unread' : 'New reply', tone: BmTone.error, icon: Icons.mark_email_unread_outlined, dense: true),
                      ]),
                      const SizedBox(height: 6),
                      Text(meta.join(' · '), style: theme.textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Text(
                        inquiry['last_message_preview'] as String? ?? inquiry['message'] as String? ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: unread ? FontWeight.w600 : FontWeight.w400),
                      ),
                    ]),
                  ),
                  ?actions,
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Owner inbox: every inquiry is grouped by the specific boarding house it is about.
class OwnerInquiriesPage extends StatefulWidget {
  const OwnerInquiriesPage({super.key, this.initialHouseId, this.onChanged});
  final int? initialHouseId;
  final VoidCallback? onChanged;
  @override
  State<OwnerInquiriesPage> createState() => _OwnerInquiriesPageState();
}

class _OwnerInquiriesPageState extends State<OwnerInquiriesPage> {
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _counts = [];
  int? _houseId;
  String _status = 'all';
  bool _unreadOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _houseId = widget.initialHouseId;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        BoardMapApi.instance.getOwnerInquiries(houseId: _houseId, status: _status == 'all' ? null : _status, unreadOnly: _unreadOnly),
        BoardMapApi.instance.getOwnerInquiryCounts(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0];
        _counts = results[1];
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _open(Map<String, dynamic> inquiry) async {
    await InquiryThreadScreen.open(context, (inquiry['id'] as num).toInt());
    widget.onChanged?.call();
    if (mounted) _load();
  }

  Future<void> _quickStatus(Map<String, dynamic> inquiry, String status) async {
    try {
      await BoardMapApi.instance.setInquiryStatus((inquiry['id'] as num).toInt(), status);
      widget.onChanged?.call();
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _markRead(Map<String, dynamic> inquiry) async {
    try {
      await BoardMapApi.instance.markInquiryRead((inquiry['id'] as num).toInt());
      widget.onChanged?.call();
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _viewHouse(Map<String, dynamic> inquiry) async {
    try {
      final json = await BoardMapApi.instance.getOwnerHouse((inquiry['boarding_house_id'] as num).toInt());
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 860),
            child: Column(children: [
              Expanded(child: SingleChildScrollView(child: ListingDetailsView(house: BoardingHouse.fromJson(json), showStatus: true))),
              Align(alignment: Alignment.centerRight, child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
              )),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final totalUnread = _counts.fold<int>(0, (t, c) => t + ((c['unread'] as num?)?.toInt() ?? 0));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(children: [
            Expanded(child: Text('Inquiries', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900))),
            if (totalUnread > 0)
              Chip(avatar: Icon(Icons.mark_email_unread_outlined, color: colors.error), label: Text('$totalUnread unread')),
            IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 6),
          Text('Each inquiry shows the boarding house and room type the renter asked about.', style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 14),
          Text('By boarding house', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
              label: Text('All listings${totalUnread > 0 ? ' · $totalUnread new' : ''}'),
              selected: _houseId == null,
              onSelected: (_) {
                setState(() => _houseId = null);
                _load();
              },
            ),
            for (final count in _counts)
              ChoiceChip(
                avatar: ((count['unread'] as num?) ?? 0) > 0
                    ? CircleAvatar(backgroundColor: colors.error, child: Text('${count['unread']}', style: TextStyle(color: colors.onError, fontSize: 12)))
                    : null,
                label: Text('${count['house_name']} — ${((count['unread'] as num?) ?? 0) == 0 ? 'no new inquiries' : '${count['unread']} new'}'),
                selected: _houseId == (count['boarding_house_id'] as num).toInt(),
                onSelected: (_) {
                  setState(() => _houseId = (count['boarding_house_id'] as num).toInt());
                  _load();
                },
              ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder(), isDense: true),
                items: [for (final entry in _statusFilters.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value))],
                onChanged: (value) {
                  setState(() => _status = value ?? 'all');
                  _load();
                },
              ),
            ),
            FilterChip(
              label: const Text('Unread only'),
              selected: _unreadOnly,
              onSelected: (value) {
                setState(() => _unreadOnly = value);
                _load();
              },
            ),
          ]),
          const SizedBox(height: 14),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Card(child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: const Text('Could not load inquiries.'),
              subtitle: Text(_error!),
              trailing: TextButton(onPressed: _load, child: const Text('Retry')),
            ))
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Column(children: [
                Icon(Icons.inbox_outlined, size: 48, color: colors.outline),
                const SizedBox(height: 8),
                Text(_houseId == null && _status == 'all' && !_unreadOnly
                    ? 'No inquiries yet. Renters\' questions about your approved listings will appear here.'
                    : 'No inquiries match these filters.', textAlign: TextAlign.center),
              ]),
            )
          else
            for (final inquiry in _items)
              InquiryCard(
                inquiry: inquiry,
                forOwner: true,
                onOpen: () => _open(inquiry),
                actions: PopupMenuButton<String>(
                  tooltip: 'Inquiry actions',
                  onSelected: (value) {
                    switch (value) {
                      case 'view' || 'respond':
                        _open(inquiry);
                      case 'house':
                        _viewHouse(inquiry);
                      case 'read':
                        _markRead(inquiry);
                      default:
                        _quickStatus(inquiry, value);
                    }
                  },
                  itemBuilder: (_) {
                    final status = inquiry['status'] as String? ?? 'open';
                    final done = _finished(status);
                    return [
                      const PopupMenuItem(value: 'view', child: Text('View inquiry')),
                      const PopupMenuItem(value: 'house', child: Text('View boarding house')),
                      if (!done) const PopupMenuItem(value: 'respond', child: Text('Respond')),
                      if (!done && status != 'accepted') const PopupMenuItem(value: 'accepted', child: Text('Accept')),
                      if (!done) const PopupMenuItem(value: 'declined', child: Text('Decline')),
                      if (inquiry['unread'] == true) const PopupMenuItem(value: 'read', child: Text('Mark as read')),
                      if (!done) const PopupMenuItem(value: 'closed', child: Text('Close inquiry')),
                      if (done) const PopupMenuItem(value: 'open', child: Text('Reopen')),
                    ];
                  },
                ),
              ),
        ],
      ),
    );
  }
}

/// Renter view of the inquiries they sent.
class RenterInquiriesPage extends StatefulWidget {
  const RenterInquiriesPage({super.key, this.onChanged});
  final VoidCallback? onChanged;
  @override
  State<RenterInquiriesPage> createState() => _RenterInquiriesPageState();
}

class _RenterInquiriesPageState extends State<RenterInquiriesPage> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await BoardMapApi.instance.getMyInquiries();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final unread = _items.where((i) => i['unread'] == true).length;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(children: [
            Expanded(child: Text('My inquiries', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900))),
            if (unread > 0) Chip(label: Text('$unread new ${unread == 1 ? 'reply' : 'replies'}')),
            IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
          ]),
          Text('Questions you sent to boarding house owners and their replies.', style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 14),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Card(child: ListTile(
              title: const Text('Could not load your inquiries.'),
              subtitle: Text(_error!),
              trailing: TextButton(onPressed: _load, child: const Text('Retry')),
            ))
          else if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('You have not sent any inquiries yet. Open a listing and choose "Send inquiry".', textAlign: TextAlign.center),
            )
          else
            for (final inquiry in _items)
              InquiryCard(
                inquiry: inquiry,
                forOwner: false,
                onOpen: () async {
                  await InquiryThreadScreen.open(context, (inquiry['id'] as num).toInt());
                  widget.onChanged?.call();
                  if (mounted) _load();
                },
              ),
        ],
      ),
    );
  }
}

/// A single inquiry conversation. Opening it marks it as read for the viewer.
class InquiryThreadScreen extends StatefulWidget {
  const InquiryThreadScreen({super.key, required this.inquiryId});
  final int inquiryId;

  static Future<void> open(BuildContext context, int inquiryId) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => InquiryThreadScreen(inquiryId: inquiryId)),
  );

  @override
  State<InquiryThreadScreen> createState() => _InquiryThreadScreenState();
}

class _InquiryThreadScreenState extends State<InquiryThreadScreen> {
  final _reply = TextEditingController();
  Map<String, dynamic>? _inquiry;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  int? get _me => (BoardMapApi.instance.user?['id'] as num?)?.toInt();
  bool get _isOwner => _inquiry != null && (_inquiry!['owner_id'] as num?)?.toInt() == _me;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final inquiry = await BoardMapApi.instance.markInquiryRead(widget.inquiryId);
      if (!mounted) return;
      setState(() {
        _inquiry = inquiry;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _send() async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      final updated = await BoardMapApi.instance.sendInquiryMessage(widget.inquiryId, text);
      _reply.clear();
      if (mounted) setState(() => _inquiry = updated);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _setStatus(String status, String label) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$label this inquiry?'),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Message (optional)', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(label)),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (confirmed != true) return;
    try {
      final updated = await BoardMapApi.instance.setInquiryStatus(widget.inquiryId, status, note: text.isEmpty ? null : text);
      if (mounted) setState(() => _inquiry = updated);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final inquiry = _inquiry;
    return Scaffold(
      appBar: AppBar(title: Text(inquiry?['house_name'] as String? ?? 'Inquiry')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || inquiry == null
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error ?? 'Inquiry not found'),
              const SizedBox(height: 8),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ]))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(children: [
                  _header(colors, inquiry),
                  const Divider(height: 1),
                  Expanded(child: _messages(colors, inquiry)),
                  _composer(colors, inquiry),
                ]),
              ),
            ),
    );
  }

  Widget _header(ColorScheme colors, Map<String, dynamic> inquiry) {
    final status = inquiry['status'] as String? ?? 'open';
    final done = _finished(status);
    final roomType = (inquiry['room_type'] as String?)?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(inquiry['house_name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          _StatusPill(status, inquiry['status_label'] as String? ?? status),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            'Room type: ${roomType.isEmpty ? 'not specified' : roomType}',
            if (_isOwner) 'Renter: ${inquiry['renter_name']}',
            'Sent ${_dateTime(inquiry['created_at'])}',
          ].join(' · '),
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        if (_isOwner && (inquiry['renter_contact_number'] != null || inquiry['renter_email'] != null))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText(
              [inquiry['renter_contact_number'], inquiry['renter_email']].whereType<String>().join(' · '),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_isOwner && !done && status != 'accepted')
            FilledButton.tonalIcon(onPressed: () => _setStatus('accepted', 'Accept'), icon: const Icon(Icons.check), label: const Text('Accept')),
          if (_isOwner && !done)
            OutlinedButton.icon(onPressed: () => _setStatus('declined', 'Decline'), icon: const Icon(Icons.block), label: const Text('Decline')),
          if (!done)
            OutlinedButton.icon(onPressed: () => _setStatus('closed', 'Close'), icon: const Icon(Icons.task_alt), label: const Text('Close')),
          if (!_isOwner && !done)
            TextButton.icon(onPressed: () => _setStatus('cancelled', 'Cancel'), icon: const Icon(Icons.cancel_outlined), label: const Text('Cancel inquiry')),
          if (_isOwner && done)
            OutlinedButton.icon(onPressed: () => _setStatus('open', 'Reopen'), icon: const Icon(Icons.refresh), label: const Text('Reopen')),
        ]),
      ]),
    );
  }

  Widget _messages(ColorScheme colors, Map<String, dynamic> inquiry) {
    final messages = ((inquiry['messages'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (messages.isEmpty) return const Center(child: Text('No messages yet.'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: messages.length,
      itemBuilder: (_, index) {
        final message = messages[index];
        final mine = (message['sender_id'] as num?)?.toInt() == _me;
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: mine ? colors.primaryContainer : colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  mine ? 'You' : '${message['sender_name']}${message['sender_role'] == 'owner' ? ' (owner)' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                const SizedBox(height: 4),
                SelectableText(message['message'] as String? ?? '', style: const TextStyle(fontSize: 15, height: 1.4)),
                const SizedBox(height: 4),
                Text(_dateTime(message['created_at']), style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _composer(ColorScheme colors, Map<String, dynamic> inquiry) {
    final status = inquiry['status'] as String? ?? 'open';
    if (_finished(status)) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          _isOwner
              ? 'This inquiry is ${inquiry['status_label']?.toString().toLowerCase()}. Reopen it to continue the conversation.'
              : 'This inquiry is ${inquiry['status_label']?.toString().toLowerCase()}. Send a new inquiry from the listing if you still need help.',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _reply,
              minLines: 1,
              maxLines: 4,
              maxLength: 5000,
              decoration: InputDecoration(
                hintText: _isOwner ? 'Reply to the renter' : 'Write a message to the owner',
                border: const OutlineInputBorder(),
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Send',
            onPressed: _sending ? null : _send,
            icon: _sending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
          ),
        ]),
      ),
    );
  }
}
