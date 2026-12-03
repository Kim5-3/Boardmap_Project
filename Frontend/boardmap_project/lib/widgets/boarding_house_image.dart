import 'package:flutter/material.dart';

import '../models/boarding_house.dart';
import '../services/api_service.dart';

/// Cover photo of a listing with a consistent placeholder.
///
/// Images are decoded at the size they are shown (times the device pixel ratio) rather
/// than at full resolution, which keeps grids of cards fast and memory-light.
class BoardingHouseImage extends StatelessWidget {
  const BoardingHouseImage({
    super.key,
    required this.house,
    required this.width,
    required this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
  });

  final BoardingHouse house;
  final double width;
  final double height;
  final BoxFit fit;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: borderRadius,
    child: SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(builder: (context, constraints) {
        final url = house.imageUrls.isEmpty ? null : house.imageUrls.first;
        if (url == null) return const ListingImagePlaceholder();
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final shownWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 800.0;
        return Image.network(
          BoardMapApi.urlFor(url).toString(),
          fit: fit,
          width: width,
          height: height,
          cacheWidth: (shownWidth * ratio).round().clamp(64, 1600),
          semanticLabel: 'Photo of ${house.name}',
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
          errorBuilder: (_, _, _) => const ListingImagePlaceholder(),
        );
      }),
    ),
  );
}

/// Neutral placeholder shown when a listing has no photo or it fails to load.
class ListingImagePlaceholder extends StatelessWidget {
  const ListingImagePlaceholder({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.home_work_outlined, size: 36, color: scheme.outline),
          if (label != null) ...[
            const SizedBox(height: 6),
            Text(label!, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
        ]),
      ),
    );
  }
}
