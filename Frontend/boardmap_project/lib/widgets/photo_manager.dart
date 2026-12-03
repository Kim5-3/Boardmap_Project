import 'package:flutter/material.dart';

import '../data/image_picker.dart';
import '../models/boarding_house.dart';
import '../services/api_service.dart';

const maxListingPhotos = 12;
const maxPhotoBytes = 5 * 1024 * 1024;

/// A photo chosen on this device that has not been uploaded yet.
class LocalPhoto {
  LocalPhoto(this.file, {this.kind = 'property'});
  final PickedBoardMapImage file;
  String kind;
}

String? photoProblem(PickedBoardMapImage file) {
  final name = file.name.toLowerCase();
  final allowed = name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.png') || name.endsWith('.webp');
  if (!allowed) return '${file.name}: use a JPG, PNG, or WebP photo.';
  if (file.bytes.lengthInBytes > maxPhotoBytes) return '${file.name}: larger than 5 MB.';
  if (file.bytes.isEmpty) return '${file.name}: the file is empty.';
  return null;
}

/// Uploads local photos in order and reports progress; returns the latest listing JSON.
Future<Map<String, dynamic>?> uploadLocalPhotos(
  BuildContext context,
  int houseId,
  List<LocalPhoto> photos,
) async {
  if (photos.isEmpty) return null;
  final progress = ValueNotifier<int>(0);
  Map<String, dynamic>? latest;
  final failures = <String>[];
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Uploading photos'),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, done, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Uploaded $done of ${photos.length}'),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: photos.isEmpty ? null : done / photos.length),
            ],
          ),
        ),
      ),
    ),
  );
  for (final photo in photos) {
    try {
      latest = await BoardMapApi.instance.uploadHouseImage(houseId, photo.file.name, photo.file.bytes, kind: photo.kind);
    } catch (error) {
      failures.add('${photo.file.name}: $error');
    }
    progress.value++;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  progress.dispose();
  if (failures.isNotEmpty && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Some photos were not uploaded'),
        content: Text('${failures.join('\n')}\n\nYou can add them again from Edit listing › Photos.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('OK'))],
      ),
    );
  }
  return latest;
}

/// Photo management for the listing form.
///
/// Without [houseId] it manages [local] photos to upload after the listing is saved.
/// With [houseId] every action (upload, delete, reorder, replace) is saved immediately.
class PhotoManager extends StatefulWidget {
  const PhotoManager({
    super.key,
    this.houseId,
    this.remote = const [],
    required this.local,
    this.liveListing = false,
    this.onRemoteChanged,
    this.onLocalChanged,
  });

  final int? houseId;
  final List<ListingImage> remote;
  final List<LocalPhoto> local;
  final bool liveListing;
  final ValueChanged<Map<String, dynamic>>? onRemoteChanged;
  final VoidCallback? onLocalChanged;

  @override
  State<PhotoManager> createState() => _PhotoManagerState();
}

class _PhotoManagerState extends State<PhotoManager> {
  bool _busy = false;
  String? _busyLabel;
  double? _progress;

  bool get _remoteMode => widget.houseId != null;
  int get _count => widget.remote.length + widget.local.length;

  void _toast(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run(String label, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) _toast(error.toString());
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _add() async {
    final remaining = maxListingPhotos - _count;
    if (remaining <= 0) {
      _toast('A listing can have up to $maxListingPhotos photos. Delete one to add another.');
      return;
    }
    List<PickedBoardMapImage> picked;
    try {
      picked = await pickBoardMapImages();
    } catch (error) {
      _toast('Could not read those photos: $error');
      return;
    }
    if (!mounted || picked.isEmpty) return;
    final problems = <String>[];
    final accepted = <PickedBoardMapImage>[];
    for (final file in picked) {
      final problem = photoProblem(file);
      if (problem != null) {
        problems.add(problem);
      } else if (accepted.length < remaining) {
        accepted.add(file);
      } else {
        problems.add('${file.name}: the $maxListingPhotos-photo limit was reached.');
      }
    }
    if (problems.isNotEmpty) _toast(problems.join('\n'));
    if (accepted.isEmpty) return;
    if (!_remoteMode) {
      setState(() => widget.local.addAll(accepted.map(LocalPhoto.new)));
      widget.onLocalChanged?.call();
      return;
    }
    await _run('Uploading', () async {
      for (var i = 0; i < accepted.length; i++) {
        setState(() {
          _busyLabel = 'Uploading ${i + 1} of ${accepted.length}';
          _progress = i / accepted.length;
        });
        final updated = await BoardMapApi.instance.uploadHouseImage(widget.houseId!, accepted[i].name, accepted[i].bytes);
        widget.onRemoteChanged?.call(updated);
      }
      if (widget.liveListing && mounted) {
        _toast('Photos uploaded. Renters will see them after an administrator reviews them.');
      }
    });
  }

  Future<bool> _confirmDelete({required bool last}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(last ? 'Delete the last photo?' : 'Delete this photo?'),
        content: Text(last
            ? 'Your listing will have no photos. Renters are much less likely to inquire about listings without photos.'
            : 'This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Keep it')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialogContext).colorScheme.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteRemote(ListingImage image) async {
    if (!await _confirmDelete(last: _count == 1)) return;
    await _run('Deleting', () async {
      await BoardMapApi.instance.deleteHouseImage(widget.houseId!, image.id);
      final updated = await BoardMapApi.instance.getOwnerHouse(widget.houseId!);
      widget.onRemoteChanged?.call(updated);
    });
  }

  Future<void> _deleteLocal(int index) async {
    if (!await _confirmDelete(last: _count == 1)) return;
    setState(() => widget.local.removeAt(index));
    widget.onLocalChanged?.call();
  }

  Future<void> _moveRemote(int from, int to) async {
    final ids = widget.remote.map((image) => image.id).toList();
    final id = ids.removeAt(from);
    ids.insert(to, id);
    await _run('Saving order', () async {
      final updated = await BoardMapApi.instance.reorderHouseImages(widget.houseId!, ids);
      widget.onRemoteChanged?.call(updated);
    });
  }

  void _moveLocal(int from, int to) {
    setState(() {
      final photo = widget.local.removeAt(from);
      widget.local.insert(to, photo);
    });
    widget.onLocalChanged?.call();
  }

  Future<void> _replaceRemote(ListingImage image) async {
    List<PickedBoardMapImage> picked;
    try {
      picked = await pickBoardMapImages(multiple: false);
    } catch (error) {
      _toast('Could not read that photo: $error');
      return;
    }
    if (picked.isEmpty || !mounted) return;
    final problem = photoProblem(picked.first);
    if (problem != null) {
      _toast(problem);
      return;
    }
    await _run('Replacing', () async {
      final updated = await BoardMapApi.instance.replaceHouseImage(widget.houseId!, image.id, picked.first.name, picked.first.bytes);
      widget.onRemoteChanged?.call(updated);
      if (widget.liveListing && mounted) _toast('Photo replaced. The new photo appears to renters after review.');
    });
  }

  Future<void> _setKindRemote(ListingImage image, String kind) async {
    await _run('Saving', () async {
      final updated = await BoardMapApi.instance.updateHouseImage(widget.houseId!, image.id, kind: kind);
      widget.onRemoteChanged?.call(updated);
    });
  }

  void _preview(Widget image, String caption) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          InteractiveViewer(child: image),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filledTonal(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close), tooltip: 'Close'),
          ),
          if (caption.isNotEmpty)
            Positioned(left: 8, bottom: 8, child: Chip(label: Text(caption))),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tiles = <Widget>[
      for (var i = 0; i < widget.remote.length; i++) _remoteTile(i, widget.remote[i]),
      for (var i = 0; i < widget.local.length; i++) _localTile(i, widget.local[i]),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Add clear photos of the building, rooms, bathroom, and common areas. The first photo is the cover photo. '
          'JPG, PNG, or WebP, up to 5 MB each, $maxListingPhotos photos maximum.',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        if (widget.liveListing) ...[
          const SizedBox(height: 6),
          Text(
            'This listing is live. New or replaced photos appear to renters after an administrator approves them.',
            style: TextStyle(color: colors.tertiary, fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          ...tiles,
          if (_count < maxListingPhotos) _addTile(colors),
        ]),
        if (_busy) ...[
          const SizedBox(height: 12),
          Text(_busyLabel ?? 'Working…'),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: _progress),
        ],
        const SizedBox(height: 8),
        Text('$_count of $maxListingPhotos photos', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
      ],
    );
  }

  Widget _addTile(ColorScheme colors) => InkWell(
    onTap: _busy ? null : _add,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      width: 168,
      height: 168,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.primary, width: 1.5),
        color: colors.primaryContainer.withValues(alpha: .35),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_photo_alternate_outlined, size: 36, color: colors.primary),
          const SizedBox(height: 6),
          Text('Add photos', style: TextStyle(color: colors.primary, fontWeight: FontWeight.w700)),
        ],
      ),
    ),
  );

  Widget _frame({
    required Widget image,
    required int index,
    required int total,
    required String kind,
    required VoidCallback onPreview,
    required VoidCallback onDelete,
    required void Function(int from, int to) onMove,
    required ValueChanged<String> onKind,
    VoidCallback? onReplace,
    bool pendingReview = false,
    bool notUploaded = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 168,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Stack(
              children: [
                InkWell(onTap: onPreview, child: SizedBox(width: 168, height: 112, child: image)),
                if (index == 0)
                  Positioned(left: 6, top: 6, child: _badge('Cover photo', colors.primary, colors.onPrimary)),
                if (pendingReview)
                  Positioned(left: 6, bottom: 6, child: _badge('Awaiting review', colors.tertiary, colors.onTertiary)),
                if (notUploaded)
                  Positioned(left: 6, bottom: 6, child: _badge('Not uploaded yet', colors.secondary, colors.onSecondary)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Move earlier',
                    visualDensity: VisualDensity.compact,
                    onPressed: _busy || index == 0 ? null : () => onMove(index, index - 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Move later',
                    visualDensity: VisualDensity.compact,
                    onPressed: _busy || index == total - 1 ? null : () => onMove(index, index + 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  const Spacer(),
                  PopupMenuButton<String>(
                    tooltip: 'Photo options',
                    enabled: !_busy,
                    onSelected: (value) {
                      switch (value) {
                        case 'cover':
                          onMove(index, 0);
                        case 'replace':
                          onReplace?.call();
                        case 'property' || 'room':
                          onKind(value);
                        case 'delete':
                          onDelete();
                      }
                    },
                    itemBuilder: (_) => [
                      if (index != 0) const PopupMenuItem(value: 'cover', child: Text('Make cover photo')),
                      if (onReplace != null) const PopupMenuItem(value: 'replace', child: Text('Replace photo')),
                      CheckedPopupMenuItem(value: 'property', checked: kind == 'property', child: const Text('Building / common area')),
                      CheckedPopupMenuItem(value: 'room', checked: kind == 'room', child: const Text('Room photo')),
                      const PopupMenuDivider(),
                      const PopupMenuItem(value: 'delete', child: Text('Delete photo')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color background, Color foreground) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w700)),
  );

  Widget _remoteTile(int index, ListingImage image) {
    Widget picture() => Image.network(
      BoardMapApi.urlFor(image.url).toString(),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: Color(0xFFDDE8D7),
        child: Center(child: Text('Photo unavailable', textAlign: TextAlign.center)),
      ),
    );
    return _frame(
      image: picture(),
      index: index,
      total: widget.remote.length,
      kind: image.kind,
      pendingReview: !image.approved,
      onPreview: () => _preview(Image.network(BoardMapApi.urlFor(image.url).toString(), fit: BoxFit.contain), image.kind == 'room' ? 'Room' : ''),
      onDelete: () => _deleteRemote(image),
      onMove: _moveRemote,
      onKind: (kind) => _setKindRemote(image, kind),
      onReplace: () => _replaceRemote(image),
    );
  }

  Widget _localTile(int index, LocalPhoto photo) => _frame(
    image: Image.memory(photo.file.bytes, fit: BoxFit.cover),
    index: widget.remote.length + index,
    total: _count,
    kind: photo.kind,
    notUploaded: _remoteMode,
    onPreview: () => _preview(Image.memory(photo.file.bytes, fit: BoxFit.contain), photo.file.name),
    onDelete: () => _deleteLocal(index),
    onMove: (from, to) => _moveLocal(from - widget.remote.length, (to - widget.remote.length).clamp(0, widget.local.length - 1)),
    onKind: (kind) {
      setState(() => photo.kind = kind);
      widget.onLocalChanged?.call();
    },
  );
}
