import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/boarding_house.dart';
import '../models/listing_options.dart';
import '../services/api_service.dart';
import '../widgets/listing_details.dart';
import '../widgets/map_layers.dart';
import '../widgets/photo_manager.dart';
import 'location_picker_screen.dart';

const _otherLabel = 'Other…';

/// Follow-up questions shown when an owner selects certain choices.
const _detailPrompts = <String, Map<String, String>>{
  'amenity': {
    'Air Conditioning': 'Which rooms have aircon? Is there an extra charge?',
    'Wi-Fi': 'Provider or speed, and whether it covers all rooms (optional)',
    'Parking': 'Motorcycle, car, or both? Any fee?',
    'Washing Machine': 'Free to use or paid per load?',
    'Kitchen': 'Shared or private? Is cooking equipment provided?',
    'Refrigerator': 'Shared or in each room?',
  },
  'bathroom': {
    'Shared Bathroom': 'How many tenants share each bathroom?',
    'Shared Toilet': 'How many tenants share each toilet?',
    'Hot Shower': 'In all bathrooms or only some?',
  },
  'rule': {
    'Curfew': 'Curfew time, e.g. 10:00 PM',
    'Quiet Hours': 'Quiet hours, e.g. 10 PM – 6 AM',
    'Visitors Allowed': 'Visiting hours and where visitors may stay',
    'Cleanliness Requirements': 'For example, a weekly cleaning schedule',
    'Advance Payment Required': 'How many months in advance?',
    'Security Deposit Required': 'When and how is it refunded?',
    'Pets Allowed': 'Which pets, and any conditions?',
  },
  'safety': {
    'Security Guard': 'Hours on duty',
    'CCTV': 'Which areas are covered?',
  },
  'accessibility': {
    'Near CSU Cabadbaran Campus': 'About how far? e.g. 5-minute walk',
    'Near Transportation': 'Which terminal or route?',
  },
};

const _bedArrangements = ['Single bed', 'Double-deck (bunk) bed', 'Double bed', 'Queen bed', 'Mattress only', 'No bed provided'];
const _bathroomArrangements = ['Private bathroom in the room', 'Shared bathroom', 'Shared toilet, private shower', 'Private toilet, shared shower'];

class _FeatureDraft {
  _FeatureDraft({String details = '', double? amount, this.custom = false})
    : details = TextEditingController(text: details),
      amount = TextEditingController(text: amount == null ? '' : _plainNumber(amount));
  final TextEditingController details;
  final TextEditingController amount;
  final bool custom;
  void dispose() {
    details.dispose();
    amount.dispose();
  }
}

class _RoomDraft {
  _RoomDraft({this.id, required this.roomType, required this.unit, RoomOption? from})
    : total = TextEditingController(text: from?.totalUnits?.toString() ?? ''),
      available = TextEditingController(text: from == null ? '' : '${from.availableUnits}'),
      occupants = TextEditingController(text: from?.maxOccupants?.toString() ?? (unit == 'bed' ? '1' : '')),
      price = TextEditingController(text: from?.monthlyPrice == null ? '' : _plainNumber(from!.monthlyPrice!)),
      bed = from?.bedArrangement ?? '',
      bathroom = from?.bathroomArrangement ?? '',
      status = from?.availabilityStatus ?? 'Available';
  final int? id;
  String roomType;
  String unit;
  final TextEditingController total, available, occupants, price;
  String bed, bathroom, status;
  bool get isBed => unit == 'bed';

  void dispose() {
    total.dispose();
    available.dispose();
    occupants.dispose();
    price.dispose();
  }
}

String _plainNumber(double value) => value == value.roundToDouble() ? value.round().toString() : value.toStringAsFixed(2);
double? _money(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '').trim());
int? _count(TextEditingController c) => int.tryParse(c.text.trim());

/// Create or edit a boarding house listing.
class ListingFormScreen extends StatefulWidget {
  const ListingFormScreen({super.key, this.houseId});
  final int? houseId;

  static Future<bool?> open(BuildContext context, {int? houseId}) => Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => ListingFormScreen(houseId: houseId)),
  );

  @override
  State<ListingFormScreen> createState() => _ListingFormScreenState();
}

class _ListingFormScreenState extends State<ListingFormScreen> {
  static const _steps = [
    ('Basic information', Icons.info_outline),
    ('Location', Icons.place_outlined),
    ('Rooms & pricing', Icons.bed_outlined),
    ('Facilities', Icons.chair_outlined),
    ('Rules & policies', Icons.rule_outlined),
    ('Photos', Icons.photo_library_outlined),
    ('Review & submit', Icons.fact_check_outlined),
  ];

  ListingOptions? _options;
  String? _loadError;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  int _step = 0;
  int? _houseId;
  String _status = 'Draft';
  String? _rejectionReason;
  bool _hasPendingChanges = false;
  List<ListingImage> _remoteImages = [];
  final List<LocalPhoto> _localPhotos = [];
  final Map<int, List<String>> _stepErrors = {};

  final _name = TextEditingController();
  final _description = TextEditingController();
  final _contactPerson = TextEditingController();
  final _contactNumber = TextEditingController();
  final _contactEmail = TextEditingController();
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  final _weekly = TextEditingController();
  final _daily = TextEditingController();
  final _deposit = TextEditingController();
  final _advance = TextEditingController();
  final _paymentTerms = TextEditingController();
  final _otherCharges = TextEditingController();
  final _ruleNotes = TextEditingController();
  final _propertyOther = TextEditingController();
  final _barangayOther = TextEditingController();
  final _genderOther = TextEditingController();
  final _managementOther = TextEditingController();
  String? _propertyType;
  String? _barangay;
  String? _gender;
  String? _management;
  bool _offersShortStay = false;
  LatLng? _location;
  String? _locationAddress;
  final List<_RoomDraft> _rooms = [];
  // Map literals keep insertion order, so selections display in the order chosen.
  final Map<String, Map<String, _FeatureDraft>> _features = {
    for (final category in featureCategoryInfo.keys) category: <String, _FeatureDraft>{},
  };

  bool get _isLive => const {'Approved', 'Unavailable', 'Suspended'}.contains(_status);
  bool get _canSubmit => _status == 'Draft' || _status == 'Rejected';

  @override
  void initState() {
    super.initState();
    _houseId = widget.houseId;
    _load();
    for (final controller in _allControllers) {
      controller.addListener(_markDirty);
    }
  }

  List<TextEditingController> get _allControllers => [
    _name, _description, _contactPerson, _contactNumber, _contactEmail, _address, _landmark, _weekly, _daily,
    _deposit, _advance, _paymentTerms, _otherCharges, _ruleNotes, _propertyOther, _barangayOther, _genderOther,
    _managementOther,
  ];

  void _markDirty() {
    if (!_dirty && !_loading) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    for (final controller in _allControllers) {
      controller.dispose();
    }
    for (final room in _rooms) {
      room.dispose();
    }
    for (final drafts in _features.values) {
      for (final draft in drafts.values) {
        draft.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final options = await BoardMapApi.instance.getListingOptions();
      Map<String, dynamic>? json;
      if (_houseId != null) json = await BoardMapApi.instance.getOwnerHouse(_houseId!);
      if (!mounted) return;
      _options = options;
      if (json != null) {
        _applyExisting(json);
        for (final room in _rooms) {
          for (final controller in [room.total, room.available, room.occupants, room.price]) {
            controller.addListener(_markDirty);
          }
        }
      } else {
        _contactNumber.text = BoardMapApi.instance.user?['contact_number'] as String? ?? '';
        _contactPerson.text = BoardMapApi.instance.user?['full_name'] as String? ?? '';
      }
      setState(() {
        _loading = false;
        _dirty = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = error.toString();
        });
      }
    }
  }

  /// Prefill from the saved listing, showing staged (pending review) values where present.
  void _applyExisting(Map<String, dynamic> json) {
    final pending = (json['pending_changes'] as Map<String, dynamic>?) ?? const {};
    final merged = {...json, ...pending};
    if (pending['features'] is Map) {
      merged['features'] = {...(json['features'] as Map<String, dynamic>? ?? {}), ...(pending['features'] as Map<String, dynamic>)};
    }
    final house = BoardingHouse.fromJson(merged);
    final options = _options!;
    _status = normalizeListingStatus(json['status'] as String?);
    _rejectionReason = json['rejection_reason'] as String?;
    _hasPendingChanges = json['has_pending_changes'] as bool? ?? false;
    _remoteImages = BoardingHouse.fromJson(json).images;
    _name.text = house.name;
    _description.text = house.description;
    _contactPerson.text = house.contactPerson;
    _contactNumber.text = house.contactNumber;
    _contactEmail.text = house.contactEmail;
    _address.text = house.location;
    _landmark.text = house.landmark;
    _propertyType = _pick(house.propertyType, options.propertyTypes, _propertyOther);
    _management = house.managementType.isEmpty ? null : _pick(house.managementType, options.managementTypes, _managementOther);
    _barangay = house.barangay.isEmpty ? null : _pick(house.barangay, options.barangays, _barangayOther);
    _gender = house.genderPolicy.isEmpty ? null : _pick(house.genderPolicy, options.genderPolicies, _genderOther);
    _location = house.hasCoordinates ? LatLng(house.latitude!, house.longitude!) : null;
    _weekly.text = house.weeklyRent == null ? '' : _plainNumber(house.weeklyRent!);
    _daily.text = house.dailyRent == null ? '' : _plainNumber(house.dailyRent!);
    _offersShortStay = house.weeklyRent != null || house.dailyRent != null;
    _deposit.text = house.securityDeposit == null ? '' : _plainNumber(house.securityDeposit!);
    _advance.text = house.advancePayment == null ? '' : _plainNumber(house.advancePayment!);
    _paymentTerms.text = house.depositTerms;
    _otherCharges.text = house.otherCharges;
    _ruleNotes.text = house.rules;
    _rooms.addAll([
      for (final room in house.rooms)
        _RoomDraft(id: room.id, roomType: room.roomType, unit: room.unit, from: room),
    ]);
    if (_rooms.isEmpty && house.roomType.isNotEmpty && house.roomType != 'Not specified') {
      // Listings created before itemized rooms: start from their single room type.
      _rooms.add(_RoomDraft(roomType: house.roomType, unit: options.roomType(house.roomType)?.unit ?? 'room')
        ..available.text = '${house.availableRooms}'
        ..price.text = house.price > 0 ? '${house.price}' : '');
    }
    for (final entry in house.features.entries) {
      final known = options.featureChoices(entry.key).map((o) => o.toLowerCase()).toSet();
      for (final feature in entry.value) {
        _features[entry.key]?[feature.value] = _FeatureDraft(
          details: feature.details,
          amount: feature.amount,
          custom: !known.contains(feature.value.toLowerCase()),
        );
      }
    }
    if (house.curfewDetails.isNotEmpty && _features['rule']!.containsKey('Curfew')) {
      final draft = _features['rule']!['Curfew']!;
      if (draft.details.text.isEmpty) draft.details.text = house.curfewDetails;
    }
  }

  String _pick(String value, List<String> options, TextEditingController other) {
    for (final option in options) {
      if (option.toLowerCase() == value.toLowerCase()) return option;
    }
    other.text = value;
    return _otherLabel;
  }

  String _resolved(String? choice, TextEditingController other) =>
      choice == _otherLabel ? other.text.trim() : (choice ?? '');

  // ------------------------------------------------------------------ validation

  static final _phone = RegExp(r'^[+0-9() .-]{7,32}$');
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  List<String> _validate(int step) {
    final errors = <String>[];
    switch (step) {
      case 0:
        if (_name.text.trim().length < 2) errors.add('Enter the boarding house name.');
        if (_resolved(_propertyType, _propertyOther).isEmpty) errors.add('Choose the property type.');
        final phone = _contactNumber.text.trim();
        if (phone.isNotEmpty && !_phone.hasMatch(phone)) errors.add('Enter a valid contact number, e.g. 0917 123 4567.');
        final email = _contactEmail.text.trim();
        if (email.isNotEmpty && !_email.hasMatch(email)) errors.add('Enter a valid email address or leave it blank.');
      case 1:
        if (_address.text.trim().length < 2) errors.add('Enter the complete address.');
        if (_resolved(_barangay, _barangayOther).isEmpty) errors.add('Choose the barangay.');
        if (_location == null) errors.add('Pin the exact location on the map.');
      case 2:
        if (_rooms.isEmpty) errors.add('Add at least one room type.');
        for (final room in _rooms) {
          final price = _money(room.price);
          final total = _count(room.total);
          final available = _count(room.available);
          if (price == null || price <= 0) errors.add('${room.roomType}: enter the monthly price.');
          if (room.available.text.trim().isNotEmpty && available == null) errors.add('${room.roomType}: available must be a whole number.');
          if (total != null && available != null && available > total) {
            errors.add('${room.roomType}: available ${room.isBed ? 'beds' : 'rooms'} cannot be more than the total.');
          }
        }
        for (final (label, controller) in [('Weekly rate', _weekly), ('Daily rate', _daily), ('Security deposit', _deposit), ('Advance payment', _advance)]) {
          if (controller.text.trim().isNotEmpty && (_money(controller) == null || _money(controller)! < 0)) {
            errors.add('$label must be an amount in pesos.');
          }
        }
      case 3:
        for (final entry in _features['utility']!.entries) {
          final amount = entry.value.amount.text.trim();
          if (amount.isNotEmpty && _money(entry.value.amount) == null) errors.add('${entry.key}: the estimated cost must be a number.');
        }
      case 4:
        final rules = _features['rule']!.keys.map((r) => r.toLowerCase()).toSet();
        for (final pair in _options?.conflictingRules ?? const <List<String>>[]) {
          if (pair.length == 2 && rules.contains(pair[0].toLowerCase()) && rules.contains(pair[1].toLowerCase())) {
            errors.add('"${pair[0]}" and "${pair[1]}" contradict each other. Keep only one.');
          }
        }
        if (_gender == _otherLabel && _genderOther.text.trim().isEmpty) errors.add('Describe the gender policy or choose one.');
    }
    return errors;
  }

  bool _checkStep(int step) {
    final errors = _validate(step);
    setState(() => errors.isEmpty ? _stepErrors.remove(step) : _stepErrors[step] = errors);
    return errors.isEmpty;
  }

  // ------------------------------------------------------------------ payload

  Map<String, Object?> _payload() {
    double? optionalMoney(TextEditingController c) => c.text.trim().isEmpty ? null : _money(c);
    final curfew = _features['rule']!['Curfew']?.details.text.trim() ?? '';
    return {
      'name': _name.text.trim(),
      'property_type': _resolved(_propertyType, _propertyOther),
      'management_type': _resolved(_management, _managementOther),
      'description': _description.text.trim(),
      'contact_person': _contactPerson.text.trim(),
      'contact_number': _contactNumber.text.trim(),
      'contact_email': _contactEmail.text.trim(),
      'location': _address.text.trim().length >= 2 ? _address.text.trim() : 'Cabadbaran City',
      'barangay': _resolved(_barangay, _barangayOther),
      'landmark': _landmark.text.trim(),
      'latitude': _location?.latitude,
      'longitude': _location?.longitude,
      'weekly_rent': _offersShortStay ? optionalMoney(_weekly) : null,
      'daily_rent': _offersShortStay ? optionalMoney(_daily) : null,
      'security_deposit': optionalMoney(_deposit),
      'advance_payment': optionalMoney(_advance),
      'deposit_terms': _paymentTerms.text.trim(),
      'other_charges': _otherCharges.text.trim(),
      'gender_policy': _resolved(_gender, _genderOther),
      'rules': _ruleNotes.text.trim(),
      'curfew_details': curfew,
      'rooms': [
        for (final room in _rooms)
          {
            'id': ?room.id,
            'room_type': room.roomType,
            'total_units': _count(room.total),
            'available_units': _count(room.available) ?? 0,
            'max_occupants': _count(room.occupants),
            'monthly_price': _money(room.price),
            'bed_arrangement': room.bed,
            'bathroom_arrangement': room.bathroom,
            'availability_status': room.status,
          },
      ],
      'features': {
        for (final entry in _features.entries)
          entry.key: [
            for (final feature in entry.value.entries)
              {
                'value': feature.key,
                'details': feature.value.details.text.trim(),
                'amount': _money(feature.value.amount),
              },
          ],
      },
    };
  }

  BoardingHouse _previewHouse() {
    final payload = _payload();
    final rooms = (payload['rooms'] as List).cast<Map<String, Object?>>();
    final prices = rooms.map((r) => r['monthly_price'] as double?).whereType<double>().toList()..sort();
    final available = rooms.fold<int>(0, (total, r) => total + ((r['available_units'] as int?) ?? 0));
    return BoardingHouse.fromJson({
      ...payload,
      'id': _houseId,
      'price': prices.isEmpty ? 0 : prices.first,
      'min_price': prices.isEmpty ? null : prices.first,
      'max_price': prices.isEmpty ? null : prices.last,
      'available_rooms': available,
      'room_type': rooms.isEmpty ? '' : rooms.first['room_type'],
      'room_types': [for (final r in rooms) r['room_type']],
      'rooms': [
        for (final r in rooms)
          {...r, 'unit': _options?.roomType(r['room_type'] as String)?.unit ?? 'room',
            'availability_status': ((r['available_units'] as int?) ?? 0) <= 0 && r['availability_status'] != 'Not Available' ? 'Full' : r['availability_status']},
      ],
      'image_urls': [for (final image in _remoteImages) image.url],
      'status': _status,
    });
  }

  // ------------------------------------------------------------------ saving

  Future<void> _save({required bool submit}) async {
    if (_name.text.trim().length < 2) {
      setState(() {
        _step = 0;
        _stepErrors[0] = ['Enter the boarding house name before saving.'];
      });
      return;
    }
    if (submit) {
      for (var step = 0; step < 5; step++) {
        if (!_checkStep(step)) {
          setState(() => _step = step);
          _toast('Please complete "${_steps[step].$1}" before submitting.');
          return;
        }
      }
      final confirmed = await _confirmSubmit();
      if (confirmed != true || !mounted) return;
    } else if (_isLive) {
      for (var step = 0; step < 5; step++) {
        if (!_checkStep(step)) {
          setState(() => _step = step);
          _toast('Please fix "${_steps[step].$1}" before saving.');
          return;
        }
      }
    }
    setState(() => _saving = true);
    try {
      Map<String, dynamic> saved;
      if (_houseId == null) {
        saved = await BoardMapApi.instance.createHouse({..._payload(), 'status': 'Draft'});
        _houseId = (saved['id'] as num).toInt();
      } else {
        saved = await BoardMapApi.instance.updateHouse(_houseId!, _payload());
      }
      if (!mounted) return;
      if (_localPhotos.isNotEmpty) {
        final afterPhotos = await uploadLocalPhotos(context, _houseId!, List.of(_localPhotos));
        if (afterPhotos != null) saved = afterPhotos;
        _localPhotos.clear();
      }
      var message = _isLive
          ? (saved['save_result'] == 'changes_pending_review'
              ? 'Saved. Price and availability changes are live now. Other changes will appear after an administrator approves them.'
              : 'Changes saved.')
          : 'Draft saved. You can finish it later from My Listings.';
      if (submit) {
        saved = await BoardMapApi.instance.updateHouse(_houseId!, {'status': 'Pending'});
        message = 'Submitted for review. You will be notified when an administrator approves it.';
      } else if (_status == 'Pending') {
        message = 'Changes saved. Your listing is still waiting for review.';
      }
      if (!mounted) return;
      setState(() {
        _status = normalizeListingStatus(saved['status'] as String?);
        _hasPendingChanges = saved['has_pending_changes'] as bool? ?? false;
        _remoteImages = BoardingHouse.fromJson(saved).images;
        _dirty = false;
        _saving = false;
      });
      _toast(message);
      if (submit || _isLive) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Could not save the listing'),
          content: Text(error.message),
          actions: [FilledButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<bool?> _confirmSubmit() {
    final house = _previewHouse();
    final warnings = [
      if (_remoteImages.isEmpty && _localPhotos.isEmpty) 'No photos. Listings without photos get far fewer inquiries.',
      if (_contactNumber.text.trim().isEmpty) 'No contact number. Renters can only reach you through BoardMap.',
      if (_description.text.trim().isEmpty) 'No description.',
    ];
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Submit for administrator review?'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${house.name} · ${house.propertyType} · ${house.displayRoomTypes.length} room type(s) · ${house.priceLabel}/month'),
              const SizedBox(height: 10),
              const Text('An administrator checks the details and location before renters can see the listing. You can keep editing while it is pending.'),
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final warning in warnings)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.warning_amber_rounded, size: 18, color: Theme.of(dialogContext).colorScheme.tertiary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(warning)),
                  ]),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Submit')),
        ],
      ),
    );
  }

  void _toast(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _confirmDiscard() async {
    if (!_dirty && _localPhotos.isEmpty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your unsaved changes will be lost. Use "Save draft" to keep them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave == true;
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_dirty && _localPhotos.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) Navigator.pop(context, false);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_houseId == null ? 'Add boarding house' : 'Edit listing'),
          actions: [
            if (!_loading && _loadError == null && MediaQuery.sizeOf(context).width >= 600)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(child: _statusChip(colors)),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Could not open the listing form. $_loadError', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ]),
              )
            : Column(
                children: [
                  _progress(colors),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 880),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._banners(colors),
                              Text(_steps[_step].$1, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text('Step ${_step + 1} of ${_steps.length}', style: TextStyle(color: colors.onSurfaceVariant)),
                              const SizedBox(height: 16),
                              if (_stepErrors[_step] case final errors?) _errorBox(colors, errors),
                              _stepBody(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  _bottomBar(colors),
                ],
              ),
      ),
    );
  }

  Widget _statusChip(ColorScheme colors) => Chip(
    avatar: Icon(_isLive ? Icons.public : Icons.edit_note, size: 18),
    label: Text(_hasPendingChanges ? '$_status · changes pending review' : _status),
  );

  List<Widget> _banners(ColorScheme colors) => [
    if (_status == 'Rejected' && _rejectionReason != null)
      _banner(colors.errorContainer, colors.onErrorContainer, Icons.report_outlined,
          'An administrator asked for corrections: $_rejectionReason\nUpdate the listing and submit it again.'),
    if (_status == 'Suspended')
      _banner(colors.errorContainer, colors.onErrorContainer, Icons.block,
          'An administrator suspended this listing${_rejectionReason == null ? '' : ': $_rejectionReason'}. Your edits will be reviewed before it can return.'),
    if (_isLive && _status != 'Suspended')
      _banner(colors.tertiaryContainer, colors.onTertiaryContainer, Icons.info_outline,
          'This listing is live. Price and availability changes apply right away. Other changes (name, address, location, rooms, facilities, rules, photos) are checked by an administrator first; renters keep seeing the approved version until then.'),
    if (_status == 'Pending')
      _banner(colors.secondaryContainer, colors.onSecondaryContainer, Icons.hourglass_top,
          'Waiting for administrator review. You can still update the details.'),
  ];

  Widget _banner(Color background, Color foreground, IconData icon, String text) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: foreground),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: TextStyle(color: foreground, height: 1.4))),
    ]),
  );

  Widget _errorBox(ColorScheme colors, List<String> errors) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: colors.errorContainer, borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final error in errors) Text('• $error', style: TextStyle(color: colors.onErrorContainer)),
    ]),
  );

  Widget _progress(ColorScheme colors) => DecoratedBox(
    decoration: BoxDecoration(color: colors.surface, border: Border(bottom: BorderSide(color: colors.outlineVariant))),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        for (var i = 0; i < _steps.length; i++) ...[
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() => _step = i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: i == _step ? colors.primary : _stepErrors.containsKey(i) ? colors.error : colors.surfaceContainerHighest,
                  child: _stepErrors.containsKey(i)
                      ? Icon(Icons.priority_high, size: 15, color: colors.onError)
                      : Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: i == _step ? colors.onPrimary : colors.onSurface)),
                ),
                const SizedBox(width: 6),
                Text(_steps[i].$1, style: TextStyle(fontWeight: i == _step ? FontWeight.w800 : FontWeight.w500)),
              ]),
            ),
          ),
          if (i < _steps.length - 1) Icon(Icons.chevron_right, size: 18, color: colors.outline),
        ],
      ]),
    ),
  );

  Widget _bottomBar(ColorScheme colors) => DecoratedBox(
    decoration: BoxDecoration(
      color: colors.surface,
      border: Border(top: BorderSide(color: colors.outlineVariant)),
      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          if (_step > 0)
            OutlinedButton.icon(onPressed: _saving ? null : () => setState(() => _step--), icon: const Icon(Icons.arrow_back), label: const Text('Back')),
          const Spacer(),
          if (!_isLive)
            TextButton.icon(
              onPressed: _saving ? null : () => _save(submit: false),
              icon: const Icon(Icons.save_outlined),
              label: Text(_status == 'Pending' ? 'Save changes' : 'Save draft'),
            ),
          const SizedBox(width: 8),
          if (_step < _steps.length - 1)
            FilledButton.icon(
              onPressed: _saving ? null : () {
                if (_checkStep(_step)) setState(() => _step++);
              },
              icon: const Icon(Icons.arrow_forward),
              label: const Text('Next'),
            )
          else if (_isLive)
            FilledButton.icon(
              onPressed: _saving ? null : () => _save(submit: false),
              icon: _saving ? _spinner() : const Icon(Icons.save),
              label: const Text('Save changes'),
            )
          else if (_canSubmit)
            FilledButton.icon(
              onPressed: _saving ? null : () => _save(submit: true),
              icon: _saving ? _spinner() : const Icon(Icons.send),
              label: const Text('Submit for review'),
            ),
        ]),
      ),
    ),
  );

  Widget _spinner() => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));

  Widget _stepBody() => switch (_step) {
    0 => _basicStep(),
    1 => _locationStep(),
    2 => _roomsStep(),
    3 => _facilitiesStep(),
    4 => _rulesStep(),
    5 => _photosStep(),
    _ => _reviewStep(),
  };

  // ------------------------------------------------------------------ field helpers

  Widget _text(TextEditingController controller, String label, {String? hint, String? help, bool required = false,
      int maxLines = 1, TextInputType? keyboard, String? prefix, int? maxLength}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: controller,
      maxLines: maxLines,
      minLines: maxLines > 1 ? 2 : 1,
      maxLength: maxLength,
      keyboardType: keyboard,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        hintText: hint,
        helperText: help,
        helperMaxLines: 3,
        prefixText: prefix,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _choice(String label, String? value, List<String> options, ValueChanged<String?> onChanged,
      TextEditingController other, {String? help, bool required = false, bool searchable = false}) {
    final items = [...options, _otherLabel];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (searchable)
          InkWell(
            onTap: () async {
              final picked = await _searchPick(label, items);
              if (picked != null) {
                onChanged(picked);
                _markDirty();
              }
            },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: required ? '$label *' : label,
                helperText: help,
                border: const OutlineInputBorder(),
                suffixIcon: const Icon(Icons.search),
              ),
              child: Text(value ?? 'Choose…', style: TextStyle(color: value == null ? Theme.of(context).colorScheme.onSurfaceVariant : null)),
            ),
          )
        else
          DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: required ? '$label *' : label, helperText: help, border: const OutlineInputBorder()),
            items: [for (final option in items) DropdownMenuItem(value: option, child: Text(option))],
            onChanged: (picked) {
              onChanged(picked);
              _markDirty();
            },
          ),
        if (value == _otherLabel) ...[
          const SizedBox(height: 8),
          TextField(
            controller: other,
            decoration: InputDecoration(labelText: 'Describe the $label'.toLowerCase().replaceFirst('describe', 'Describe'), border: const OutlineInputBorder()),
          ),
        ],
      ]),
    );
  }

  Future<String?> _searchPick(String title, List<String> items) => showDialog<String>(
    context: context,
    builder: (dialogContext) {
      var query = '';
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final visible = items.where((item) => item == _otherLabel || item.toLowerCase().contains(query.toLowerCase())).toList();
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              height: 440,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search', border: OutlineInputBorder()),
                  onChanged: (value) => setDialogState(() => query = value),
                ),
                const SizedBox(height: 8),
                Expanded(child: ListView(children: [
                  for (final item in visible)
                    ListTile(title: Text(item), onTap: () => Navigator.pop(dialogContext, item)),
                ])),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel'))],
          );
        },
      );
    },
  );

  Widget _sectionTitle(String title, [String? help]) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      if (help != null) Text(help, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]),
  );

  // ------------------------------------------------------------------ steps

  Widget _basicStep() {
    final options = _options!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _text(_name, 'Boarding house name', hint: "Example: Maria's Boarding House", required: true, maxLength: 160),
      _choice('Property type', _propertyType, options.propertyTypes, (v) => setState(() => _propertyType = v), _propertyOther,
          required: true, help: 'Pick the closest match. Use Other if none fits.'),
      _text(_description, 'Description', maxLines: 5, maxLength: 5000,
          hint: 'What makes your place a good home? Mention the neighborhood, building, and who it suits.',
          help: 'Write in your own words. Rooms, prices, and facilities are asked separately.'),
      _choice('Who manages the property? (optional)', _management, options.managementTypes, (v) => setState(() => _management = v), _managementOther),
      _sectionTitle('Contact details', 'Shown to renters on your listing. Renters can also message you through BoardMap.'),
      _text(_contactPerson, 'Contact person', hint: 'Owner or caretaker name'),
      _text(_contactNumber, 'Contact number', hint: '0917 123 4567', keyboard: TextInputType.phone),
      _text(_contactEmail, 'Email (optional)', keyboard: TextInputType.emailAddress),
    ]);
  }

  Widget _locationStep() {
    final options = _options!;
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _choice('Barangay', _barangay, options.barangays, (v) => setState(() => _barangay = v), _barangayOther,
          required: true, searchable: true),
      _text(_address, 'Complete address', required: true, maxLines: 2,
          hint: 'House no., street, purok, Barangay, Cabadbaran City',
          help: 'Write it the way a tricycle driver would find it.'),
      _text(_landmark, 'Nearby landmark', hint: 'Example: across the barangay hall, beside a sari-sari store'),
      _sectionTitle('Exact location on the map *', 'Renters find listings on the map, so the pin must be on your building.'),
      Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_location != null)
            SizedBox(
              height: 220,
              child: FlutterMap(
                key: ValueKey(_location),
                options: MapOptions(initialCenter: _location!, initialZoom: 18, interactionOptions: const InteractionOptions(flags: InteractiveFlag.none)),
                children: [
                  ...boardMapTileLayers(MapLayerKind.hybrid),
                  MarkerLayer(markers: [
                    Marker(point: _location!, width: 46, height: 46, alignment: Alignment.topCenter, child: Icon(Icons.location_pin, color: colors.error, size: 46)),
                  ]),
                  boardMapAttribution(MapLayerKind.hybrid),
                ],
              ),
            )
          else
            Container(
              height: 120,
              color: colors.surfaceContainerHighest,
              alignment: Alignment.center,
              child: const Text('No location pinned yet'),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_location != null) ...[
                Text('Latitude ${_location!.latitude.toStringAsFixed(6)} · Longitude ${_location!.longitude.toStringAsFixed(6)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (_locationAddress != null) Text(_locationAddress!, style: TextStyle(color: colors.onSurfaceVariant)),
                const SizedBox(height: 8),
              ],
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: () async {
                    final picked = await LocationPickerScreen.open(context, initial: _location);
                    if (picked != null && mounted) {
                      setState(() {
                        _location = picked.point;
                        _locationAddress = picked.address;
                        _dirty = true;
                        _stepErrors.remove(1);
                      });
                    }
                  },
                  icon: const Icon(Icons.map_outlined),
                  label: Text(_location == null ? 'Set location on map' : 'Change location'),
                ),
                TextButton.icon(
                  onPressed: () => showLocationHelp(context),
                  icon: const Icon(Icons.help_outline),
                  label: const Text('How do I find my exact location?'),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    ]);
  }

  Widget _roomsStep() {
    final options = _options!;
    final colors = Theme.of(context).colorScheme;
    final property = _resolved(_propertyType, _propertyOther).toLowerCase();
    final suggestion = property.contains('dorm') ? 'Dormitory Bed' : property.contains('bedspace') ? 'Bedspace' : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Add each kind of room or bed you offer. Each one can have its own price and availability.',
          style: TextStyle(color: colors.onSurfaceVariant)),
      const SizedBox(height: 12),
      for (var i = 0; i < _rooms.length; i++) _roomCard(i, _rooms[i], options),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonalIcon(onPressed: () => _addRoom(options), icon: const Icon(Icons.add), label: const Text('Add room type')),
        if (suggestion != null && _rooms.every((r) => r.roomType != suggestion))
          ActionChip(
            avatar: const Icon(Icons.lightbulb_outline, size: 18),
            label: Text('Suggested for this property: $suggestion'),
            onPressed: () => _insertRoom(suggestion, options),
          ),
      ]),
      const SizedBox(height: 20),
      _sectionTitle('Payment terms', 'Renters compare total costs, so list every required payment.'),
      LayoutBuilder(builder: (context, constraints) {
        final half = constraints.maxWidth >= 560 ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
        return Wrap(spacing: 12, children: [
          SizedBox(width: half, child: _text(_deposit, 'Security deposit', prefix: '₱ ', keyboard: TextInputType.number, help: 'Leave blank if none')),
          SizedBox(width: half, child: _text(_advance, 'Advance payment', prefix: '₱ ', keyboard: TextInputType.number, help: 'Leave blank if none')),
        ]);
      }),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('I also offer weekly or daily rates'),
        value: _offersShortStay,
        onChanged: (value) => setState(() {
          _offersShortStay = value;
          _dirty = true;
        }),
      ),
      if (_offersShortStay)
        LayoutBuilder(builder: (context, constraints) {
          final half = constraints.maxWidth >= 560 ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
          return Wrap(spacing: 12, children: [
            SizedBox(width: half, child: _text(_weekly, 'Weekly rate', prefix: '₱ ', keyboard: TextInputType.number)),
            SizedBox(width: half, child: _text(_daily, 'Daily rate', prefix: '₱ ', keyboard: TextInputType.number)),
          ]);
        }),
      _text(_paymentTerms, 'Payment terms (optional)', maxLines: 2, hint: 'Example: 1 month deposit + 1 month advance, rent due every 5th'),
      _text(_otherCharges, 'Other charges (optional)', maxLines: 2, hint: 'Example: ₱100/month garbage fee'),
      Text('Utility charges (electricity, water, internet) are entered in Facilities › Utilities.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
    ]);
  }

  Future<void> _addRoom(ListingOptions options) async {
    final taken = _rooms.map((r) => r.roomType.toLowerCase()).toSet();
    final labels = options.roomTypes.map((o) => o.label).where((l) => !taken.contains(l.toLowerCase())).toList();
    final picked = await _searchPick('Choose a room type', labels);
    if (picked == null || !mounted) return;
    var label = picked;
    if (picked == _otherLabel) {
      final custom = await _askText('Describe the room type', 'Example: Loft room');
      if (custom == null || custom.trim().isEmpty) return;
      label = custom.trim();
      if (taken.contains(label.toLowerCase())) {
        _toast('$label is already listed. Edit that entry instead.');
        return;
      }
    }
    _insertRoom(label, options);
  }

  void _insertRoom(String label, ListingOptions options) {
    final option = options.roomType(label);
    final lower = label.toLowerCase();
    final unit = option?.unit ?? (lower.contains('bed') || lower.contains('dorm') ? 'bed' : 'room');
    setState(() {
      final room = _RoomDraft(roomType: label, unit: unit);
      for (final controller in [room.total, room.available, room.occupants, room.price]) {
        controller.addListener(_markDirty);
      }
      _rooms.add(room);
      _dirty = true;
      _stepErrors.remove(2);
    });
  }

  Future<String?> _askText(String title, String hint) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('Add')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Widget _roomCard(int index, _RoomDraft room, ListingOptions options) {
    final colors = Theme.of(context).colorScheme;
    final noun = room.isBed ? 'beds' : 'rooms';
    final available = _count(room.available);
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(room.isBed ? Icons.single_bed_outlined : Icons.bed_outlined, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(room.roomType, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            IconButton(
              tooltip: 'Remove ${room.roomType}',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: Text('Remove ${room.roomType}?'),
                    content: const Text('Renters will no longer see this room type.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok == true) {
                  setState(() {
                    _rooms.removeAt(index).dispose();
                    _dirty = true;
                  });
                }
              },
              icon: const Icon(Icons.delete_outline),
            ),
          ]),
          if (room.isBed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('Counted per bed: renters rent one bed in a shared room.', style: TextStyle(color: colors.onSurfaceVariant)),
            ),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 640 ? 4 : constraints.maxWidth >= 380 ? 2 : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, children: [
              SizedBox(width: width, child: _text(room.price, room.isBed ? 'Price per bed / month' : 'Monthly price', required: true, prefix: '₱ ', keyboard: TextInputType.number)),
              SizedBox(width: width, child: _text(room.total, 'Total $noun', keyboard: TextInputType.number, help: 'How many you have')),
              SizedBox(width: width, child: _text(room.available, 'Available $noun', keyboard: TextInputType.number, help: 'Vacant right now')),
              SizedBox(width: width, child: _text(room.occupants, room.isBed ? 'People per bed' : 'Max occupants', keyboard: TextInputType.number)),
            ]);
          }),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth >= 640 ? (constraints.maxWidth - 24) / 3 : constraints.maxWidth;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(width: width, child: _inlineChoice('Bed arrangement', room.bed, _bedArrangements, (v) => setState(() => room.bed = v))),
              SizedBox(width: width, child: _inlineChoice('Bathroom', room.bathroom, _bathroomArrangements, (v) => setState(() => room.bathroom = v))),
              SizedBox(
                width: width,
                child: DropdownButtonFormField<String>(
                  initialValue: options.availabilityStatuses.contains(room.status) ? room.status : 'Available',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Availability', border: OutlineInputBorder()),
                  items: [for (final s in options.availabilityStatuses) DropdownMenuItem(value: s, child: Text(s))],
                  onChanged: (value) => setState(() {
                    room.status = value ?? room.status;
                    _dirty = true;
                  }),
                ),
              ),
            ]);
          }),
          if (available == 0 && room.status != 'Not Available')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('With 0 available, renters will see this room type as Full.', style: TextStyle(color: colors.tertiary)),
            ),
        ]),
      ),
    );
  }

  Widget _inlineChoice(String label, String value, List<String> choices, ValueChanged<String> onChanged) {
    final known = value.isEmpty || choices.contains(value);
    return DropdownButtonFormField<String>(
      initialValue: value.isEmpty ? null : (known ? value : _otherLabel),
      isExpanded: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), helperText: known ? null : value),
      items: [for (final c in [...choices, _otherLabel]) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))],
      onChanged: (picked) async {
        if (picked == null) return;
        if (picked == _otherLabel) {
          final custom = await _askText(label, 'Describe it');
          if (custom != null && custom.trim().isNotEmpty) onChanged(custom.trim());
        } else {
          onChanged(picked);
        }
        _markDirty();
      },
    );
  }

  Widget _facilitiesStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (final category in const ['bathroom', 'amenity', 'utility', 'safety']) _featurePicker(category),
  ]);

  Widget _rulesStep() {
    final options = _options!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _featurePicker('rule'),
      _text(_ruleNotes, 'Other rules or notes (optional)', maxLines: 3, hint: 'Anything renters should know before moving in'),
      _choice('Gender and occupancy policy', _gender, options.genderPolicies, (v) => setState(() => _gender = v), _genderOther,
          help: 'Who may stay here? Do not guess from the property name.'),
      const SizedBox(height: 8),
      _featurePicker('accessibility'),
    ]);
  }

  Widget _featurePicker(String category) {
    final colors = Theme.of(context).colorScheme;
    final info = featureCategoryInfo[category]!;
    final selected = _features[category]!;
    final choices = _options!.featureChoices(category);
    final custom = selected.entries.where((e) => e.value.custom).map((e) => e.key).toList();
    final needsCharge = _options!.utilitiesWithCharges;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(info.$1, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Text(info.$2, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final option in [...choices, ...custom])
              FilterChip(
                label: Text(option),
                selected: selected.containsKey(option),
                onSelected: (on) => _toggleFeature(category, option, on, custom: !choices.contains(option)),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Other'),
              onPressed: () async {
                final value = await _askText('Add to ${info.$1.toLowerCase()}', 'Describe it');
                if (value == null || value.trim().isEmpty) return;
                final exists = [...choices, ...selected.keys].any((o) => o.toLowerCase() == value.trim().toLowerCase());
                if (exists) {
                  _toast('"${value.trim()}" is already in the list. Select it there.');
                  return;
                }
                _toggleFeature(category, value.trim(), true, custom: true);
              },
            ),
          ]),
          for (final entry in selected.entries)
            if (_detailPrompts[category]?[entry.key] != null || (category == 'utility' && needsCharge.contains(entry.key)) || entry.value.custom)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: entry.value.details,
                      onChanged: (_) => _markDirty(),
                      decoration: InputDecoration(
                        labelText: '${entry.key}: ${category == 'utility' && needsCharge.contains(entry.key) ? 'how is it charged?' : 'details'}',
                        hintText: _detailPrompts[category]?[entry.key] ??
                            (category == 'utility' ? 'Example: submeter, ₱15 per kWh' : 'Optional details'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  if (category == 'utility' && needsCharge.contains(entry.key)) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: entry.value.amount,
                        onChanged: (_) => _markDirty(),
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Estimated ₱ / month', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ]),
              ),
        ]),
      ),
    );
  }

  void _toggleFeature(String category, String value, bool on, {bool custom = false}) {
    setState(() {
      final selected = _features[category]!;
      if (on) {
        selected[value] = _FeatureDraft(custom: custom);
        // Adapt to the answer: selecting one side of a contradicting pair clears the other.
        for (final pair in _options!.conflictingRules) {
          if (pair.length != 2) continue;
          final other = pair[0] == value ? pair[1] : pair[1] == value ? pair[0] : null;
          if (other != null && selected.containsKey(other)) {
            selected.remove(other)?.dispose();
            WidgetsBinding.instance.addPostFrameCallback((_) => _toast('Removed "$other" because it contradicts "$value".'));
          }
        }
      } else {
        selected.remove(value)?.dispose();
      }
      _dirty = true;
      _stepErrors.remove(_step);
    });
  }

  Widget _photosStep() => PhotoManager(
    houseId: _houseId,
    remote: _remoteImages,
    local: _localPhotos,
    liveListing: _isLive,
    onLocalChanged: () => setState(() {}),
    onRemoteChanged: (json) => setState(() => _remoteImages = BoardingHouse.fromJson(json).images),
  );

  Widget _reviewStep() {
    final colors = Theme.of(context).colorScheme;
    final checks = <(bool, String)>[
      (_name.text.trim().length >= 2, 'Name'),
      (_location != null, 'Exact map location'),
      (_rooms.isNotEmpty && _rooms.every((r) => (_money(r.price) ?? 0) > 0), 'Room types with prices'),
      (_resolved(_barangay, _barangayOther).isNotEmpty, 'Barangay'),
      (_remoteImages.isNotEmpty || _localPhotos.isNotEmpty, 'At least one photo (recommended)'),
      (_contactNumber.text.trim().isNotEmpty, 'Contact number (recommended)'),
      (_description.text.trim().isNotEmpty, 'Description (recommended)'),
      (_features.values.any((f) => f.isNotEmpty), 'Facilities or rules (recommended)'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Checklist', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final (done, label) in checks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? colors.primary : colors.outline, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(label)),
                ]),
              ),
            if (_localPhotos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${_localPhotos.length} photo(s) will upload when you save.', style: TextStyle(color: colors.onSurfaceVariant)),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Text('Preview: what renters will see', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Card(clipBehavior: Clip.antiAlias, child: ListingDetailsView(house: _previewHouse())),
      const SizedBox(height: 8),
      Text('Use the steps above to change anything before you ${_isLive ? 'save' : 'submit'}.', style: TextStyle(color: colors.onSurfaceVariant)),
    ]);
  }
}
