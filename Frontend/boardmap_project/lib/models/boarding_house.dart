int _parseRent(dynamic value) {
  if (value is num) return value.round();
  return double.tryParse('$value')?.round() ?? 0;
}

double? _parseDecimal(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse('$value');
}

DateTime? _parseDate(dynamic value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

List<String> _strings(dynamic value) =>
    (value as List?)?.whereType<String>().toList() ?? const [];

/// Listing statuses as stored by the API. "Active" is a legacy spelling of Approved.
String normalizeListingStatus(String? status) =>
    status == 'Active' ? 'Approved' : (status ?? 'Pending');

/// One room type offered by a listing.
class RoomOption {
  const RoomOption({
    this.id,
    required this.roomType,
    this.roomKey,
    this.unit = 'room',
    this.totalUnits,
    this.availableUnits = 0,
    this.maxOccupants,
    this.monthlyPrice,
    this.bedArrangement = '',
    this.bathroomArrangement = '',
    this.availabilityStatus = 'Available',
  });

  final int? id;
  final String roomType;
  final String? roomKey;
  final String unit;
  final int? totalUnits;
  final int availableUnits;
  final int? maxOccupants;
  final double? monthlyPrice;
  final String bedArrangement;
  final String bathroomArrangement;
  final String availabilityStatus;

  bool get isBed => unit == 'bed';
  bool get isOpen =>
      availableUnits > 0 &&
      availabilityStatus != 'Full' &&
      availabilityStatus != 'Not Available';
  String get unitLabel => isBed ? 'bed' : 'room';

  factory RoomOption.fromJson(Map<String, dynamic> json) => RoomOption(
    id: (json['id'] as num?)?.toInt(),
    roomType: json['room_type'] as String? ?? 'Room',
    roomKey: json['room_key'] as String?,
    unit: json['unit'] as String? ?? 'room',
    totalUnits: (json['total_units'] as num?)?.toInt(),
    availableUnits: (json['available_units'] as num?)?.toInt() ?? 0,
    maxOccupants: (json['max_occupants'] as num?)?.toInt(),
    monthlyPrice: _parseDecimal(json['monthly_price']),
    bedArrangement: json['bed_arrangement'] as String? ?? '',
    bathroomArrangement: json['bathroom_arrangement'] as String? ?? '',
    availabilityStatus: json['availability_status'] as String? ?? 'Available',
  );

  Map<String, Object?> toJson() => {
    if (id != null) 'id': id,
    'room_type': roomType,
    'total_units': totalUnits,
    'available_units': availableUnits,
    'max_occupants': maxOccupants,
    'monthly_price': monthlyPrice,
    'bed_arrangement': bedArrangement,
    'bathroom_arrangement': bathroomArrangement,
    'availability_status': availabilityStatus,
  };

  RoomOption copyWith({
    int? availableUnits,
    double? monthlyPrice,
    String? availabilityStatus,
  }) => RoomOption(
    id: id,
    roomType: roomType,
    roomKey: roomKey,
    unit: unit,
    totalUnits: totalUnits,
    availableUnits: availableUnits ?? this.availableUnits,
    maxOccupants: maxOccupants,
    monthlyPrice: monthlyPrice ?? this.monthlyPrice,
    bedArrangement: bedArrangement,
    bathroomArrangement: bathroomArrangement,
    availabilityStatus: availabilityStatus ?? this.availabilityStatus,
  );
}

/// A selected amenity, facility, utility, safety feature, rule, or nearby place.
class ListingFeature {
  const ListingFeature({
    required this.value,
    this.details = '',
    this.amount,
    this.isCustom = false,
  });
  final String value;
  final String details;
  final double? amount;
  final bool isCustom;

  factory ListingFeature.fromJson(Map<String, dynamic> json) => ListingFeature(
    value: json['value'] as String? ?? '',
    details: json['details'] as String? ?? '',
    amount: _parseDecimal(json['amount']),
    isCustom: json['is_custom'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'value': value,
    'details': details,
    'amount': amount,
  };

  String get label => details.trim().isEmpty ? value : '$value — ${details.trim()}';
}

class ListingImage {
  const ListingImage({
    required this.id,
    required this.url,
    this.sortOrder = 0,
    this.kind = 'property',
    this.caption = '',
    this.approved = true,
  });
  final int id;
  final String url;
  final int sortOrder;
  final String kind;
  final String caption;
  final bool approved;

  factory ListingImage.fromJson(Map<String, dynamic> json) => ListingImage(
    id: (json['id'] as num).toInt(),
    url: json['url'] as String? ?? '',
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    kind: json['kind'] as String? ?? 'property',
    caption: json['caption'] as String? ?? '',
    approved: json['approved'] as bool? ?? true,
  );
}

class BoardingHouse {
  const BoardingHouse({
    this.id,
    required this.name,
    required this.location,
    this.description = '',
    required this.price,
    required this.availableRooms,
    required this.roomType,
    required this.amenities,
    this.matchReasons = const [],
    this.rules = '',
    this.curfewDetails = '',
    this.safetyFeatures = const [],
    this.utilityDetails = const [],
    this.genderPolicy = '',
    this.depositTerms = '',
    this.campusDistanceKm,
    this.latitude,
    this.longitude,
    this.imageColor = 0xFFDCEDE2,
    this.imageUrls = const [],
    this.status = 'Approved',
    this.rejectionReason,
    this.propertyType = 'Boarding House',
    this.managementType = '',
    this.barangay = '',
    this.landmark = '',
    this.contactPerson = '',
    this.contactNumber = '',
    this.contactEmail = '',
    this.weeklyRent,
    this.dailyRent,
    this.securityDeposit,
    this.advancePayment,
    this.otherCharges = '',
    this.rooms = const [],
    this.features = const {},
    this.roomTypes = const [],
    this.typeKeys = const [],
    this.images = const [],
    this.minPrice,
    this.maxPrice,
    this.totalUnits,
    this.approvedAt,
    this.updatedAt,
    this.createdAt,
    this.availabilityConfirmedAt,
    this.hasPendingChanges = false,
    this.pendingChanges,
    this.ownerName,
    this.completeness = const [],
    this.unreadInquiries,
    this.openInquiries,
    this.distanceKm,
    this.possibleDuplicateIds = const [],
    this.ownerId,
  });

  final int? id;
  final int? ownerId;
  final String name;
  final String location;
  final String description;
  final int price;
  final int availableRooms;
  final String roomType;
  final List<String> matchReasons;
  final String rules;
  final List<String> amenities;
  final String curfewDetails;
  final List<String> safetyFeatures;
  final List<String> utilityDetails;
  final String genderPolicy;
  final String depositTerms;
  final double? campusDistanceKm;
  final double? latitude;
  final double? longitude;
  final int imageColor;
  final List<String> imageUrls;
  final String status;
  final String? rejectionReason;
  final String propertyType;
  final String managementType;
  final String barangay;
  final String landmark;
  final String contactPerson;
  final String contactNumber;
  final String contactEmail;
  final double? weeklyRent;
  final double? dailyRent;
  final double? securityDeposit;
  final double? advancePayment;
  final String otherCharges;
  final List<RoomOption> rooms;
  final Map<String, List<ListingFeature>> features;
  final List<String> roomTypes;
  final List<String> typeKeys;
  final List<ListingImage> images;
  final double? minPrice;
  final double? maxPrice;
  final int? totalUnits;
  final DateTime? approvedAt;
  final DateTime? updatedAt;
  final DateTime? createdAt;
  final DateTime? availabilityConfirmedAt;
  final bool hasPendingChanges;
  final Map<String, dynamic>? pendingChanges;
  final String? ownerName;
  final List<String> completeness;
  final int? unreadInquiries;
  final int? openInquiries;
  final double? distanceKm;
  final List<int> possibleDuplicateIds;

  bool get hasCoordinates => latitude != null && longitude != null;
  bool get isFull => availableRooms <= 0;
  bool get isPublic => status == 'Approved';

  /// Room types to show; older listings without itemized rooms show their single type.
  List<String> get displayRoomTypes =>
      roomTypes.isNotEmpty ? roomTypes : [if (roomType.isNotEmpty) roomType];

  String get priceLabel {
    final low = (minPrice ?? price).round();
    final high = (maxPrice ?? price).round();
    return low == high ? '₱${formatPeso(low)}' : '₱${formatPeso(low)}–${formatPeso(high)}';
  }

  String get availabilityLabel {
    if (rooms.isEmpty) {
      return isFull ? 'Full' : '$availableRooms ${availableRooms == 1 ? 'room' : 'rooms'} available';
    }
    if (isFull) return 'Full';
    final beds = rooms.where((r) => r.isBed && r.isOpen).fold<int>(0, (t, r) => t + r.availableUnits);
    final roomsLeft = rooms.where((r) => !r.isBed && r.isOpen).fold<int>(0, (t, r) => t + r.availableUnits);
    final parts = [
      if (roomsLeft > 0) '$roomsLeft ${roomsLeft == 1 ? 'room' : 'rooms'}',
      if (beds > 0) '$beds ${beds == 1 ? 'bed' : 'beds'}',
    ].join(' + ');
    return '$parts available';
  }

  List<ListingFeature> featuresIn(String category) => features[category] ?? const [];

  String? get coverImageUrl => imageUrls.isEmpty ? null : imageUrls.first;

  factory BoardingHouse.fromJson(Map<String, dynamic> json) {
    final featureJson = json['features'] as Map<String, dynamic>? ?? const {};
    return BoardingHouse(
      id: (json['id'] as num?)?.toInt(),
      ownerId: (json['owner_id'] as num?)?.toInt(),
      name: json['name'] as String? ?? 'Boarding house',
      location: json['location'] as String? ?? 'Location not provided',
      description: json['description'] as String? ?? '',
      price: _parseRent(json['price']),
      availableRooms: (json['available_rooms'] as num?)?.toInt() ?? 0,
      roomType: json['room_type'] as String? ?? 'Not specified',
      amenities: _strings(json['amenities']),
      rules: json['rules'] as String? ?? '',
      curfewDetails: json['curfew_details'] as String? ?? '',
      safetyFeatures: _strings(json['safety_features']),
      utilityDetails: _strings(json['utility_details']),
      genderPolicy: json['gender_policy'] as String? ?? '',
      depositTerms: json['deposit_terms'] as String? ?? '',
      campusDistanceKm: _parseDecimal(json['campus_distance_km']),
      matchReasons: _strings(json['match_reasons']),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      imageColor: 0xFFDDE8D7,
      imageUrls: _strings(json['image_urls']),
      status: normalizeListingStatus(json['status'] as String?),
      rejectionReason: json['rejection_reason'] as String?,
      propertyType: json['property_type'] as String? ?? 'Boarding House',
      managementType: json['management_type'] as String? ?? '',
      barangay: json['barangay'] as String? ?? '',
      landmark: json['landmark'] as String? ?? '',
      contactPerson: json['contact_person'] as String? ?? '',
      contactNumber: json['contact_number'] as String? ?? '',
      contactEmail: json['contact_email'] as String? ?? '',
      weeklyRent: _parseDecimal(json['weekly_rent']),
      dailyRent: _parseDecimal(json['daily_rent']),
      securityDeposit: _parseDecimal(json['security_deposit']),
      advancePayment: _parseDecimal(json['advance_payment']),
      otherCharges: json['other_charges'] as String? ?? '',
      rooms: ((json['rooms'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RoomOption.fromJson)
          .toList(),
      features: {
        for (final entry in featureJson.entries)
          entry.key: ((entry.value as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(ListingFeature.fromJson)
              .toList(),
      },
      roomTypes: _strings(json['room_types']),
      typeKeys: _strings(json['type_keys']),
      images: ((json['images'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ListingImage.fromJson)
          .toList(),
      minPrice: _parseDecimal(json['min_price']),
      maxPrice: _parseDecimal(json['max_price']),
      totalUnits: (json['total_units'] as num?)?.toInt(),
      approvedAt: _parseDate(json['approved_at']),
      updatedAt: _parseDate(json['updated_at']),
      createdAt: _parseDate(json['created_at']),
      availabilityConfirmedAt: _parseDate(json['availability_confirmed_at']),
      hasPendingChanges: json['has_pending_changes'] as bool? ?? false,
      pendingChanges: json['pending_changes'] as Map<String, dynamic>?,
      ownerName: json['owner_name'] as String?,
      completeness: _strings(json['completeness']),
      unreadInquiries: (json['unread_inquiries'] as num?)?.toInt(),
      openInquiries: (json['open_inquiries'] as num?)?.toInt(),
      distanceKm: _parseDecimal(json['distance_km']),
      possibleDuplicateIds: ((json['possible_duplicate_ids'] as List?) ?? const [])
          .whereType<num>()
          .map((v) => v.toInt())
          .toList(),
    );
  }
}

String formatPeso(num value) {
  final digits = value.round().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String formatShortDate(DateTime? date) {
  if (date == null) return '—';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

/// Stable identity for saved listings; names alone are not unique.
String boardingHouseFavoriteKey(BoardingHouse house) =>
    house.id == null ? 'name:${house.name}' : 'id:${house.id}';
