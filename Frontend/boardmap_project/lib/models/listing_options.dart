/// Predefined listing choices served by `GET /api/v1/listing-options`.
///
/// The backend owns this vocabulary so forms, filters, and Smart Search agree. Every list
/// is a starting point: the listing form always offers "Other" with a custom answer.
class RoomTypeOption {
  const RoomTypeOption({required this.label, required this.key, required this.unit});
  final String label;
  final String key;
  final String unit;
  bool get isBed => unit == 'bed';
}

class ListingOptions {
  const ListingOptions({
    required this.propertyTypes,
    required this.managementTypes,
    required this.roomTypes,
    required this.features,
    required this.utilitiesWithCharges,
    required this.conflictingRules,
    required this.genderPolicies,
    required this.availabilityStatuses,
    required this.barangays,
  });

  final List<String> propertyTypes;
  final List<String> managementTypes;
  final List<RoomTypeOption> roomTypes;
  final Map<String, List<String>> features;
  final Set<String> utilitiesWithCharges;
  final List<List<String>> conflictingRules;
  final List<String> genderPolicies;
  final List<String> availabilityStatuses;
  final List<String> barangays;

  List<String> featureChoices(String category) => features[category] ?? const [];

  RoomTypeOption? roomType(String label) {
    final wanted = label.trim().toLowerCase();
    for (final option in roomTypes) {
      if (option.label.toLowerCase() == wanted) return option;
    }
    return null;
  }

  static List<String> _strings(dynamic value) =>
      (value as List?)?.whereType<String>().toList() ?? const [];

  factory ListingOptions.fromJson(Map<String, dynamic> json) => ListingOptions(
    propertyTypes: _strings(json['property_types']),
    managementTypes: _strings(json['management_types']),
    roomTypes: ((json['room_types'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((row) => RoomTypeOption(
              label: row['label'] as String? ?? '',
              key: row['key'] as String? ?? '',
              unit: row['unit'] as String? ?? 'room',
            ))
        .toList(),
    features: {
      for (final entry in ((json['features'] as Map<String, dynamic>?) ?? const {}).entries)
        entry.key: _strings(entry.value),
    },
    utilitiesWithCharges: _strings(json['utilities_with_charges']).toSet(),
    conflictingRules: ((json['conflicting_rules'] as List?) ?? const [])
        .map((pair) => _strings(pair))
        .toList(),
    genderPolicies: _strings(json['gender_policies']),
    availabilityStatuses: _strings(json['availability_statuses']),
    barangays: _strings(json['barangays']),
  );
}

/// Human-readable names and help text for each feature category in the listing form.
const featureCategoryInfo = <String, (String, String)>{
  'bathroom': ('Bathroom and toilet', 'What bathroom and toilet facilities can tenants use?'),
  'amenity': ('Amenities', 'Select only what tenants can actually use.'),
  'utility': ('Utilities', 'Tell renters which bills are included and which they pay separately.'),
  'safety': ('Security and safety', 'Safety features help renters, especially students and parents, decide.'),
  'rule': ('House rules', 'Clear rules prevent misunderstandings later.'),
  'accessibility': ('Nearby places', 'Places within a reasonable walk. Renters see these as owner-reported.'),
};
