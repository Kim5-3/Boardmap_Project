// Shared mocked BoardMap API for widget, smoke, and screenshot tests.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final mockListing = <String, dynamic>{
  'id': 7,
  'owner_id': 3,
  'owner_name': 'Maria Santos',
  'name': 'Riverside Ladies Dormitory With A Fairly Long Name',
  'location': 'Purok 3, Poblacion 2, Cabadbaran City, Agusan del Norte',
  'description': 'Quiet place near the market and the campus.',
  'barangay': 'Poblacion 2',
  'landmark': 'Beside the barangay hall',
  'property_type': 'Dormitory',
  'price': '1200.00',
  'min_price': '1200.00',
  'max_price': '3500.00',
  'available_rooms': 5,
  'room_type': 'Dormitory Bed',
  'amenities': ['Wi-Fi', 'Study Table'],
  'safety_features': ['CCTV'],
  'utility_details': ['Electricity Separately Metered'],
  'rules': 'Keep common areas clean.',
  'curfew_details': '10 PM',
  'gender_policy': 'Female Only',
  'deposit_terms': '1 month deposit, 1 month advance',
  'status': 'Approved',
  'rejection_reason': null,
  'contact_person': 'Maria Santos',
  'contact_number': '0917 123 4567',
  'contact_email': 'owner@example.com',
  'security_deposit': '1500.00',
  'advance_payment': '1500.00',
  'latitude': 9.12301,
  'longitude': 125.53412,
  'type_keys': ['dormitory', 'shared', 'female'],
  'room_types': ['Dormitory Bed', 'Private Room'],
  'rooms': [
    {'id': 1, 'room_type': 'Dormitory Bed', 'room_key': 'dormitory', 'unit': 'bed', 'total_units': 12, 'available_units': 4, 'max_occupants': 1, 'monthly_price': '1200.00', 'bed_arrangement': 'Double-deck (bunk) bed', 'bathroom_arrangement': 'Shared bathroom', 'availability_status': 'Available'},
    {'id': 2, 'room_type': 'Private Room', 'room_key': 'private', 'unit': 'room', 'total_units': 3, 'available_units': 1, 'max_occupants': 2, 'monthly_price': '3500.00', 'bed_arrangement': '', 'bathroom_arrangement': '', 'availability_status': 'Available'},
  ],
  'features': {
    'amenity': [{'value': 'Wi-Fi', 'details': '', 'amount': null, 'is_custom': false}],
    'bathroom': [{'value': 'Shared Bathroom', 'details': '4 tenants per bathroom', 'amount': null, 'is_custom': false}],
    'utility': [{'value': 'Electricity Separately Metered', 'details': 'Submeter', 'amount': '15.00', 'is_custom': false}],
    'rule': [{'value': 'Curfew', 'details': '10 PM', 'amount': null, 'is_custom': false}],
    'accessibility': [{'value': 'Near Markets', 'details': '', 'amount': null, 'is_custom': false}],
  },
  'image_urls': ['/uploads/7/a.png'],
  'images': [
    {'id': 11, 'url': '/uploads/7/a.png', 'sort_order': 0, 'kind': 'property', 'caption': '', 'approved': true},
    {'id': 12, 'url': '/uploads/7/b.png', 'sort_order': 1, 'kind': 'room', 'caption': '', 'approved': false},
  ],
  'has_pending_changes': true,
  'pending_changes': {'name': 'Riverside Dorm (renamed)'},
  'completeness': ['No description.'],
  'unread_inquiries': 2,
  'open_inquiries': 3,
  'possible_duplicate_ids': [9],
  'created_at': '2026-11-20T08:00:00Z',
  'updated_at': '2026-11-25T08:00:00Z',
  'approved_at': '2026-11-21T08:00:00Z',
  'match_reasons': ['Room type matches: Dormitory Bed', 'Ranked by KNN similarity across approved listing data.'],
};

final mockInquiry = <String, dynamic>{
  'id': 1,
  'boarding_house_id': 7,
  'house_name': mockListing['name'],
  'house_thumbnail_url': '/uploads/7/a.png',
  'owner_id': 3,
  'renter_id': 5,
  'renter_name': 'Ana Cruz',
  'renter_email': 'ana@example.com',
  'renter_contact_number': '0918 000 0000',
  'room_id': 2,
  'room_type': 'Private Room',
  'message': 'Is the private room free next month?',
  'response': null,
  'status': 'open',
  'status_label': 'New',
  'created_at': '2026-11-24T08:00:00Z',
  'updated_at': '2026-11-24T08:00:00Z',
  'unread': true,
  'last_message_preview': 'Is the private room free next month?',
  'message_count': 2,
  'messages': [
    {'id': 1, 'sender_id': 5, 'sender_name': 'Ana Cruz', 'sender_role': 'renter', 'message': 'Is the private room free next month?', 'created_at': '2026-11-24T08:00:00Z'},
    {'id': 2, 'sender_id': 3, 'sender_name': 'Maria Santos', 'sender_role': 'owner', 'message': 'Yes, from the 1st.', 'created_at': '2026-11-24T09:00:00Z'},
  ],
};

const mockOptions = {
  'property_types': ['Boarding House', 'Dormitory', 'Apartment'],
  'management_types': ['Owner-managed'],
  'room_types': [
    {'label': 'Single Room', 'key': 'single', 'unit': 'room'},
    {'label': 'Dormitory Bed', 'key': 'dormitory', 'unit': 'bed'},
    {'label': 'Private Room', 'key': 'private', 'unit': 'room'},
  ],
  'features': {
    'amenity': ['Wi-Fi', 'Air Conditioning', 'Study Table'],
    'bathroom': ['Private Bathroom', 'Shared Bathroom'],
    'utility': ['Electricity Included', 'Electricity Separately Metered'],
    'safety': ['CCTV'],
    'rule': ['Curfew', 'No Curfew', 'No Smoking'],
    'accessibility': ['Near Markets'],
  },
  'utilities_with_charges': ['Electricity Separately Metered'],
  'conflicting_rules': [['Curfew', 'No Curfew']],
  'gender_policies': ['Male Only', 'Female Only', 'Mixed Gender'],
  'availability_statuses': ['Available', 'Limited', 'Full', 'Not Available'],
  'barangays': ['Poblacion 1', 'Poblacion 2'],
  'listing_statuses': ['Draft', 'Pending', 'Approved'],
};

http.Response mockJson(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

MockClient mockApi() => MockClient((request) async {
  final path = request.url.path;
  if (!path.startsWith('/api/')) return http.Response('', 404); // tiles, images
  return switch (path) {
    '/api/v1/listing-options' => mockJson(mockOptions),
    '/api/v1/owners/me/boarding-houses' || '/api/v1/admin/listings' || '/api/v1/boarding-houses' ||
    '/api/v1/recommendations' || '/api/v1/favorites' => mockJson([mockListing]),
    '/api/v1/owners/me/boarding-houses/7' => mockJson(mockListing),
    '/api/v1/owners/me/inquiries' || '/api/v1/users/me/inquiries' => mockJson([mockInquiry]),
    '/api/v1/owners/me/inquiry-counts' => mockJson([
      {'boarding_house_id': 7, 'house_name': mockListing['name'], 'unread': 2, 'open': 3, 'total': 4},
      {'boarding_house_id': 8, 'house_name': 'Hilltop House', 'unread': 0, 'open': 0, 'total': 0},
    ]),
    '/api/v1/inquiries/1/read' || '/api/v1/inquiries/1' => mockJson(mockInquiry),
    '/api/v1/notifications/unread-count' => mockJson({'unread': 3}),
    '/api/v1/admin/summary' => mockJson({
      'users': 6, 'renters': 1, 'owners': 4, 'owners_with_listings': 3, 'listings': 14, 'active_listings': 14,
      'inquiries': 1, 'pending_listings': 0, 'pending_reports': 0, 'listings_with_pending_changes': 1,
      'suspended_listings': 0, 'rejected_listings': 0,
    }),
    '/api/v1/admin/users' => mockJson([
      {'id': 3, 'full_name': 'Maria Santos', 'username': 'maria', 'email': 'owner@example.com', 'role': 'owner', 'created_at': '2026-11-01T00:00:00Z'},
    ]),
    '/api/v1/reports/my' || '/api/v1/admin/reports' => mockJson({'items': [mockReport], 'total': 1, 'page': 1, 'page_size': 20}),
    '/api/v1/admin/reports/statistics' => mockJson({'total': 1, 'pending': 1, 'under_review': 0, 'resolved': 0, 'rejected': 0}),
    '/api/v1/admin/activity' => mockJson({'items': [], 'total': 0, 'page': 1, 'page_size': 5}),
    _ => http.Response('{"detail":"not mocked"}', 404),
  };
});


const mockReport = <String, dynamic>{
  'id': 4,
  'reference_number': 'CBR-20261124-AB12CD34',
  'user_id': 5,
  'category': 'Incorrect Property Information',
  'subject': 'Wrong price on listing',
  'description': 'The price shown is lower than what the owner asked.',
  'attachment_url': null,
  'attachment_filename': null,
  'boarding_house_id': 7,
  'boarding_house_name': 'Riverside Ladies Dormitory',
  'status': 'Pending',
  'created_at': '2026-11-24T08:00:00Z',
  'updated_at': '2026-11-24T08:00:00Z',
  'resolved_at': null,
  'reporter_name': 'Ana Cruz',
  'reporter_username': 'ana',
  'reporter_role': 'renter',
};
