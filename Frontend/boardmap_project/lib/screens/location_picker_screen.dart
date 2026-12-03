import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../services/geocoding_service.dart';
import '../services/location_service.dart';
import '../widgets/map_layers.dart';

/// The confirmed location of a boarding house.
class PickedLocation {
  const PickedLocation(this.point, {this.address});
  final LatLng point;
  final String? address;
}

/// Full-screen map for pinning the exact boarding house location.
///
/// The pin is only placed by the owner (tap, drag, search result, or typed coordinates).
/// "My location" moves the map to the device position but never sets the pin by itself.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key, this.initial, this.title = 'Set boarding house location'});
  final LatLng? initial;
  final String title;

  static Future<PickedLocation?> open(BuildContext context, {LatLng? initial}) =>
      Navigator.of(context).push<PickedLocation>(
        MaterialPageRoute(builder: (_) => LocationPickerScreen(initial: initial), fullscreenDialog: true),
      );

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final _map = MapController();
  final _search = TextEditingController();
  LatLng? _pin;
  LatLng? _device;
  MapLayerKind _layer = MapLayerKind.hybrid;
  bool _dragging = false;
  bool _searching = false;
  bool _locating = false;
  bool _tilesFailed = false;
  int _tileGeneration = 0;
  String? _address;
  bool _addressLoading = false;
  List<GeocodedPlace> _results = const [];
  String? _searchMessage;

  @override
  void initState() {
    super.initState();
    _pin = widget.initial;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setPin(LatLng point, {bool move = false}) {
    setState(() {
      _pin = point;
      _address = null;
    });
    if (move) _map.move(point, _map.camera.zoom < 17 ? 18 : _map.camera.zoom);
  }

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (query.length < 3) {
      setState(() => _searchMessage = 'Type at least 3 letters, e.g. a street, purok, or landmark.');
      return;
    }
    final typed = parseCoordinates(query);
    if (typed != null) {
      _setPin(typed, move: true);
      setState(() => _results = const []);
      return;
    }
    setState(() {
      _searching = true;
      _searchMessage = null;
    });
    try {
      final hasCity = query.toLowerCase().contains('cabadbaran');
      final results = await GeocodingService.search(hasCity ? query : '$query, Cabadbaran City');
      if (!mounted) return;
      setState(() {
        _results = results;
        _searchMessage = results.isEmpty
            ? 'No places found. Try a nearby landmark, or zoom in and tap the building on the map.'
            : null;
      });
      if (results.length == 1) _goTo(results.first);
    } catch (_) {
      if (mounted) {
        setState(() => _searchMessage = 'Place search is unavailable. Check your connection, or find the building on the map.');
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _goTo(GeocodedPlace place) {
    // Search results are usually streets or landmarks, so move the map there and let the
    // owner tap the actual building instead of trusting the search point.
    _map.move(place.point, 18);
    setState(() => _results = const []);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Map moved to the search result. Tap your boarding house to place the pin.'),
        action: SnackBarAction(label: 'Pin here', onPressed: () => _setPin(place.point)),
      ),
    );
  }

  Future<void> _locateMe() async {
    setState(() => _locating = true);
    final result = await getBoardMapPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    final position = result.position;
    final failure = result.failure;
    if (position == null || failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text('${locationFailureMessage(failure ?? LocationFailure.unavailable, web: kIsWeb)} You can also search for the address.'),
        action: failure != null && canOpenLocationSettingsFor(failure)
            ? SnackBarAction(label: 'Settings', onPressed: () => openLocationSettingsFor(failure))
            : null,
      ));
      return;
    }
    final point = LatLng(position.latitude, position.longitude);
    setState(() => _device = point);
    _map.move(point, 18);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: const Text('Blue dot = where you are now. Only use it if you are at the boarding house.'),
        action: SnackBarAction(label: 'Pin my location', onPressed: () => _setPin(point)),
      ),
    );
  }

  Future<void> _lookupAddress() async {
    final pin = _pin;
    if (pin == null) return;
    setState(() => _addressLoading = true);
    final address = await GeocodingService.reverse(pin);
    if (!mounted || _pin != pin) return;
    setState(() {
      _address = address ?? 'No address found for this point. That is fine — the pin is what renters use.';
      _addressLoading = false;
    });
  }

  Future<void> _confirm() async {
    final pin = _pin;
    if (pin == null) return;
    if (!nearCabadbaran(pin)) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('This pin is outside Cabadbaran City'),
          content: const Text('BoardMap lists boarding houses in Cabadbaran City. Check that the pin is on your property before continuing.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Move the pin')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Use it anyway')),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    if (_address == null && !_addressLoading) await _lookupAddress();
    if (!mounted) return;
    Navigator.pop(context, PickedLocation(pin, address: _address));
  }

  Future<void> _manualEntry({bool googleMaps = false}) async {
    if (googleMaps) {
      final center = _pin ?? _map.camera.center;
      openExternalUrl('https://www.google.com/maps/@${center.latitude},${center.longitude},18z');
    }
    final point = await showDialog<LatLng>(
      context: context,
      builder: (_) => _CoordinateEntryDialog(initial: _pin, fromGoogleMaps: googleMaps),
    );
    if (point != null && mounted) _setPin(point, move: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton.icon(
            onPressed: () => showLocationHelp(context),
            icon: const Icon(Icons.help_outline),
            label: Text(wide ? 'How do I find my exact location?' : 'Help'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _runSearch(),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search a street, purok, landmark, or paste coordinates',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _searching ? null : _runSearch,
                  child: _searching
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Search'),
                ),
              ],
            ),
          ),
          if (_searchMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Align(alignment: Alignment.centerLeft, child: Text(_searchMessage!, style: TextStyle(color: colors.onSurfaceVariant))),
            ),
          if (_results.length > 1)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final place in _results)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.place_outlined),
                      title: Text(place.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () => _goTo(place),
                    ),
                ],
              ),
            ),
          Expanded(child: _mapArea(colors)),
          _bottomPanel(colors),
        ],
      ),
    );
  }

  Widget _mapArea(ColorScheme colors) => Stack(
    children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: _pin ?? cabadbaranCenter,
          initialZoom: _pin == null ? 15 : 18,
          maxZoom: 20,
          interactionOptions: InteractionOptions(
            flags: _dragging ? InteractiveFlag.none : InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onTap: (_, point) => _setPin(point),
        ),
        children: [
          ...boardMapTileLayers(_layer, generation: _tileGeneration, onTileError: () {
            if (!_tilesFailed && mounted) setState(() => _tilesFailed = true);
          }),
          if (_device != null)
            MarkerLayer(markers: [
              Marker(
                point: _device!,
                width: 22,
                height: 22,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4)],
                  ),
                ),
              ),
            ]),
          if (_pin != null)
            MarkerLayer(markers: [
              Marker(
                point: _pin!,
                width: 56,
                height: 56,
                alignment: Alignment.topCenter,
                child: Semantics(
                  label: 'Boarding house pin. Drag to adjust.',
                  child: GestureDetector(
                    onPanStart: (_) => setState(() => _dragging = true),
                    onPanUpdate: (details) {
                      final camera = _map.camera;
                      final offset = camera.latLngToScreenOffset(_pin!) + details.delta;
                      setState(() {
                        _pin = camera.screenOffsetToLatLng(offset);
                        _address = null;
                      });
                    },
                    onPanEnd: (_) => setState(() => _dragging = false),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Icon(Icons.location_pin, size: 56, color: colors.error, shadows: const [
                        Shadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          boardMapAttribution(_layer, extra: 'Search © OpenStreetMap Nominatim'),
        ],
      ),
      Positioned(
        top: 10,
        left: 10,
        child: MapLayerSelector(value: _layer, compact: MediaQuery.sizeOf(context).width < 520, onChanged: (kind) => setState(() {
          _layer = kind;
          _tilesFailed = false;
        })),
      ),
      Positioned(
        right: 10,
        top: 10,
        child: Column(
          children: [
            _mapButton(Icons.add, 'Zoom in', () => _map.move(_map.camera.center, (_map.camera.zoom + 1).clamp(3, 20))),
            const SizedBox(height: 6),
            _mapButton(Icons.remove, 'Zoom out', () => _map.move(_map.camera.center, (_map.camera.zoom - 1).clamp(3, 20))),
            const SizedBox(height: 12),
            _mapButton(_locating ? Icons.hourglass_top : Icons.my_location, 'Show my current location', _locating ? null : _locateMe),
            if (_pin != null) ...[
              const SizedBox(height: 6),
              _mapButton(Icons.center_focus_strong_outlined, 'Center on pin', () => _map.move(_pin!, 18)),
            ],
          ],
        ),
      ),
      if (_pin == null)
        Positioned(
          left: 10,
          right: 70,
          bottom: 30,
          child: Material(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Zoom in until you can see your building, then tap directly on it to place the pin.',
                style: TextStyle(color: colors.onPrimaryContainer, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      if (_tilesFailed)
        Positioned(
          left: 10,
          right: 10,
          bottom: 30,
          child: MapTilesUnavailableBanner(
            onRetry: () => setState(() {
              _tilesFailed = false;
              _tileGeneration++;
            }),
            onSwitchToStandard: _layer == MapLayerKind.standard
                ? null
                : () => setState(() {
                    _layer = MapLayerKind.standard;
                    _tilesFailed = false;
                  }),
          ),
        ),
    ],
  );

  Widget _mapButton(IconData icon, String tooltip, VoidCallback? onPressed) => MapFloatingSurface(
    child: IconButton(tooltip: tooltip, onPressed: onPressed, icon: Icon(icon)),
  );

  Widget _bottomPanel(ColorScheme colors) {
    final pin = _pin;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (pin == null)
                Text('No pin yet. Tap the map on your boarding house.', style: TextStyle(color: colors.onSurfaceVariant))
              else ...[
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _coordinate('Latitude', pin.latitude),
                    _coordinate('Longitude', pin.longitude),
                    IconButton(
                      tooltip: 'Copy coordinates',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: '${pin.latitude.toStringAsFixed(6)}, ${pin.longitude.toStringAsFixed(6)}'));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Coordinates copied.')));
                      },
                      icon: const Icon(Icons.copy, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (_addressLoading)
                  const Text('Looking up the address…')
                else if (_address != null)
                  Text('Address preview: $_address', maxLines: 2, overflow: TextOverflow.ellipsis)
                else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(onPressed: _lookupAddress, icon: const Icon(Icons.home_outlined, size: 18), label: const Text('Preview address')),
                  ),
                if (!nearCabadbaran(pin))
                  Text('This pin is outside Cabadbaran City. Check it carefully.', style: TextStyle(color: colors.error)),
                Text('Drag the pin or tap elsewhere to adjust it.', style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(onPressed: () => _manualEntry(), icon: const Icon(Icons.edit_location_alt_outlined), label: const Text('Enter coordinates')),
                  OutlinedButton.icon(onPressed: () => _manualEntry(googleMaps: true), icon: const Icon(Icons.open_in_new), label: const Text('Use Google Maps')),
                  FilledButton.icon(
                    onPressed: pin == null ? null : _confirm,
                    icon: const Icon(Icons.check),
                    label: const Text('Confirm location'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coordinate(String label, double value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      SelectableText(value.toStringAsFixed(6), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
    ],
  );
}

class _CoordinateEntryDialog extends StatefulWidget {
  const _CoordinateEntryDialog({this.initial, this.fromGoogleMaps = false});
  final LatLng? initial;
  final bool fromGoogleMaps;
  @override
  State<_CoordinateEntryDialog> createState() => _CoordinateEntryDialogState();
}

class _CoordinateEntryDialogState extends State<_CoordinateEntryDialog> {
  late final _paste = TextEditingController();
  late final _lat = TextEditingController(text: widget.initial?.latitude.toStringAsFixed(6) ?? '');
  late final _lon = TextEditingController(text: widget.initial?.longitude.toStringAsFixed(6) ?? '');
  String? _error;

  @override
  void dispose() {
    _paste.dispose();
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  void _parsePaste(String value) {
    final point = parseCoordinates(value);
    if (point != null) {
      setState(() {
        _lat.text = point.latitude.toStringAsFixed(6);
        _lon.text = point.longitude.toStringAsFixed(6);
        _error = null;
      });
    }
  }

  void _submit() {
    final lat = double.tryParse(_lat.text.trim());
    final lon = double.tryParse(_lon.text.trim());
    if (lat == null || lon == null || !validCoordinates(lat, lon)) {
      setState(() => _error = 'Latitude must be between -90 and 90, and longitude between -180 and 180. For Cabadbaran City they are about 9.1 and 125.5.');
      return;
    }
    if (lat.abs() > 60 && lon.abs() < 20) {
      setState(() => _error = 'These look swapped. Latitude (about 9.1) comes first, then longitude (about 125.5).');
      return;
    }
    Navigator.pop(context, LatLng(lat, lon));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.fromGoogleMaps ? 'Copy coordinates from Google Maps' : 'Enter coordinates'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.fromGoogleMaps) ...[
              const Text('Google Maps opened in a new tab:'),
              const SizedBox(height: 6),
              const Text('1. Find your boarding house and zoom in.\n'
                  '2. On a computer, right-click the building. On a phone, press and hold it until a red pin appears.\n'
                  '3. Copy the numbers shown (for example 9.123456, 125.539812).\n'
                  '4. Paste them below.'),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _paste,
              onChanged: _parsePaste,
              decoration: const InputDecoration(
                labelText: 'Paste coordinates or a Google Maps link',
                hintText: '9.123456, 125.539812',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: TextField(
                  controller: _lat,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Latitude', helperText: 'North–south, ≈ 9.1', border: OutlineInputBorder()),
                )),
                const SizedBox(width: 10),
                Expanded(child: TextField(
                  controller: _lon,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Longitude', helperText: 'East–west, ≈ 125.5', border: OutlineInputBorder()),
                )),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Show on map')),
    ],
  );
}

/// Step-by-step help for finding the exact boarding house location.
Future<void> showLocationHelp(BuildContext context) => showDialog<void>(
  context: context,
  builder: (dialogContext) {
    final colors = Theme.of(dialogContext).colorScheme;
    Widget step(int number, String text, IconData icon) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(backgroundColor: colors.primaryContainer, child: Text('$number', style: TextStyle(color: colors.onPrimaryContainer, fontWeight: FontWeight.w800))),
      title: Text(text),
      trailing: Icon(icon, color: colors.primary),
    );
    return AlertDialog(
      title: const Text('How do I find my exact location?'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              step(1, 'Open the location picker (the "Set location on map" button).', Icons.map_outlined),
              step(2, 'Search for your street, purok, or a nearby landmark such as a school, chapel, or store.', Icons.search),
              step(3, 'Switch to Satellite or Hybrid and zoom in until you can see the actual roofs.', Icons.satellite_alt_outlined),
              step(4, 'Tap directly on your boarding house building.', Icons.touch_app_outlined),
              step(5, 'Check that the red pin sits on the right building. Drag it to adjust.', Icons.location_pin),
              step(6, 'Press Confirm location.', Icons.check_circle_outline),
              step(7, 'BoardMap saves the latitude and longitude for you automatically.', Icons.save_outlined),
              const Divider(height: 24),
              Text('What are latitude and longitude?', style: Theme.of(dialogContext).textTheme.titleSmall),
              const SizedBox(height: 4),
              const Text('They are two numbers that point to one exact spot on Earth. Latitude is the north–south position '
                  '(about 9.1 in Cabadbaran City). Longitude is the east–west position (about 125.5). '
                  'Latitude is always written first.'),
              const SizedBox(height: 10),
              Text('Prefer Google Maps?', style: Theme.of(dialogContext).textTheme.titleSmall),
              const SizedBox(height: 4),
              const Text('Use the "Use Google Maps" button. Right-click (computer) or press and hold (phone) on your building, '
                  'copy the two numbers it shows, and paste them into BoardMap.'),
              const SizedBox(height: 10),
              Text('Using "my location"', style: Theme.of(dialogContext).textTheme.titleSmall),
              const SizedBox(height: 4),
              const Text('The location button shows where your device is now. Only pin it if you are standing at the boarding house. '
                  'BoardMap never uses your device location as the listing location unless you choose it.'),
            ],
          ),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Got it'))],
    );
  },
);
