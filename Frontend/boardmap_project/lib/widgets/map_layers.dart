import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Default map centre: Cabadbaran City, Agusan del Norte.
const cabadbaranCenter = LatLng(9.1234, 125.5398);

enum MapLayerKind { standard, satellite, hybrid }

extension MapLayerKindLabel on MapLayerKind {
  String get label => switch (this) {
    MapLayerKind.standard => 'Standard',
    MapLayerKind.satellite => 'Satellite',
    MapLayerKind.hybrid => 'Hybrid',
  };

  IconData get icon => switch (this) {
    MapLayerKind.standard => Icons.map_outlined,
    MapLayerKind.satellite => Icons.satellite_alt_outlined,
    MapLayerKind.hybrid => Icons.layers_outlined,
  };
}

const _userAgent = 'com.boardmap.boardmap_project';

// Esri World Imagery and reference overlays. These public endpoints need no API key but
// require the attribution below; production deployments should register an ArcGIS
// Location Platform account and review its usage limits.
const _esriImagery =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const _esriPlaces =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
const _esriRoads =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}';

/// Tile layers for the selected map style. [onTileError] fires when tiles fail to load;
/// change [generation] to rebuild the layers and retry failed tiles.
List<Widget> boardMapTileLayers(MapLayerKind kind, {VoidCallback? onTileError, int generation = 0}) {
  void handleError(TileImage _, Object _, StackTrace? _) => onTileError?.call();
  TileLayer layer(String url, {int maxNative = 19}) => TileLayer(
    key: ValueKey('$url#$generation'),
    urlTemplate: url,
    userAgentPackageName: _userAgent,
    maxZoom: 20,
    maxNativeZoom: maxNative,
    errorTileCallback: handleError,
  );
  return switch (kind) {
    MapLayerKind.standard => [layer('https://tile.openstreetmap.org/{z}/{x}/{y}.png')],
    MapLayerKind.satellite => [layer(_esriImagery, maxNative: 18)],
    MapLayerKind.hybrid => [
      layer(_esriImagery, maxNative: 18),
      layer(_esriRoads, maxNative: 18),
      layer(_esriPlaces, maxNative: 18),
    ],
  };
}

Widget boardMapAttribution(MapLayerKind kind, {String extra = ''}) => RichAttributionWidget(
  attributions: [
    if (kind == MapLayerKind.standard)
      const TextSourceAttribution('© OpenStreetMap contributors')
    else
      const TextSourceAttribution('Imagery © Esri, Maxar, Earthstar Geographics, and the GIS User Community'),
    if (extra.isNotEmpty) TextSourceAttribution(extra),
  ],
);

/// Compact Standard / Satellite / Hybrid switcher shown on maps.
class MapLayerSelector extends StatelessWidget {
  const MapLayerSelector({super.key, required this.value, required this.onChanged, this.compact = false});
  final MapLayerKind value;
  final ValueChanged<MapLayerKind> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => MapFloatingSurface(
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: SegmentedButton<MapLayerKind>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final kind in MapLayerKind.values)
            ButtonSegment(
              value: kind,
              icon: Icon(kind.icon, size: 18),
              label: compact ? null : Text(kind.label),
              tooltip: '${kind.label} map',
            ),
        ],
        selected: {value},
        onSelectionChanged: (selection) => onChanged(selection.first),
      ),
    ),
  );
}

/// Surface for controls floating over a map: a thin border and soft shadow keep them
/// readable over any imagery without heavy elevation.
class MapFloatingSurface extends StatelessWidget {
  const MapFloatingSurface({super.key, required this.child, this.radius = 12});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: const [BoxShadow(color: Color(0x1F101828), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// Banner shown when map tiles fail to load (offline, blocked, or provider outage).
class MapTilesUnavailableBanner extends StatelessWidget {
  const MapTilesUnavailableBanner({super.key, required this.onRetry, this.onSwitchToStandard});
  final VoidCallback onRetry;
  final VoidCallback? onSwitchToStandard;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined, color: colors.onErrorContainer, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Some map tiles could not load. Check your internet connection.',
                style: TextStyle(color: colors.onErrorContainer, fontSize: 13),
              ),
            ),
            if (onSwitchToStandard != null)
              TextButton(onPressed: onSwitchToStandard, child: const Text('Use standard map')),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
