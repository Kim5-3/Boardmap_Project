import 'package:boardmap_project/models/boarding_house.dart';
import 'package:boardmap_project/models/listing_options.dart';
import 'package:boardmap_project/screens/inquiry_screens.dart';
import 'package:boardmap_project/services/geocoding_service.dart';
import 'package:boardmap_project/widgets/listing_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _listingJson({String status = 'Approved'}) => {
  'id': 7,
  'owner_id': 3,
  'name': 'Riverside Dormitory',
  'location': 'Purok 3, Poblacion 2, Cabadbaran City',
  'barangay': 'Poblacion 2',
  'property_type': 'Dormitory',
  'price': '1200.00',
  'min_price': '1200.00',
  'max_price': '3500.00',
  'available_rooms': 5,
  'room_type': 'Dormitory Bed',
  'amenities': ['Wi-Fi'],
  'status': status,
  'security_deposit': '1500.00',
  'advance_payment': '1500.00',
  'gender_policy': 'Female Only',
  'latitude': 9.12301,
  'longitude': 125.53412,
  'type_keys': ['dormitory', 'shared', 'female'],
  'room_types': ['Dormitory Bed', 'Private Room'],
  'rooms': [
    {'id': 1, 'room_type': 'Dormitory Bed', 'unit': 'bed', 'total_units': 12, 'available_units': 4, 'monthly_price': '1200.00', 'availability_status': 'Available'},
    {'id': 2, 'room_type': 'Private Room', 'unit': 'room', 'total_units': 3, 'available_units': 1, 'monthly_price': '3500.00', 'availability_status': 'Available'},
  ],
  'features': {
    'utility': [
      {'value': 'Electricity Separately Metered', 'details': 'Submeter', 'amount': '15.00', 'is_custom': false},
    ],
    'rule': [
      {'value': 'Curfew', 'details': '10 PM', 'amount': null, 'is_custom': false},
    ],
  },
  'image_urls': <String>[],
  'images': <Map<String, dynamic>>[],
  'has_pending_changes': true,
  'created_at': '2026-11-20T08:00:00Z',
};

void main() {
  group('BoardingHouse model', () {
    test('keeps the administrator status instead of defaulting to Pending', () {
      expect(BoardingHouse.fromJson(_listingJson()).status, 'Approved');
      expect(BoardingHouse.fromJson(_listingJson(status: 'Active')).status, 'Approved');
      expect(BoardingHouse.fromJson(_listingJson(status: 'Suspended')).status, 'Suspended');
      expect(BoardingHouse.fromJson(_listingJson()).hasPendingChanges, isTrue);
    });

    test('summarizes rooms, beds, and price range for renters', () {
      final house = BoardingHouse.fromJson(_listingJson());
      expect(house.rooms, hasLength(2));
      expect(house.rooms.first.isBed, isTrue);
      expect(house.availabilityLabel, '1 room + 4 beds available');
      expect(house.priceLabel, '₱1,200–3,500');
      expect(house.featuresIn('utility').single.amount, 15);
      expect(house.typeKeys, contains('dormitory'));
    });

    test('older listings without itemized rooms still describe availability', () {
      final house = BoardingHouse.fromJson({
        'id': 1, 'name': 'Old Place', 'location': 'Town', 'price': 2000, 'available_rooms': 0, 'room_type': 'Shared',
      });
      expect(house.isFull, isTrue);
      expect(house.availabilityLabel, 'Full');
      expect(house.displayRoomTypes, ['Shared']);
    });
  });

  group('Coordinate parsing', () {
    test('reads typed coordinates and Google Maps links', () {
      expect(parseCoordinates('9.123456, 125.539812')?.latitude, closeTo(9.123456, 1e-9));
      expect(parseCoordinates('9.1 125.5')?.longitude, 125.5);
      final link = parseCoordinates('https://www.google.com/maps/place/X/@9.1234567,125.5398765,18z/data=!3d9.1230001!4d125.5390002');
      expect(link?.latitude, closeTo(9.1230001, 1e-9));
      expect(parseCoordinates('https://maps.google.com/?q=9.12,125.53')?.latitude, 9.12);
    });

    test('rejects out-of-range or missing values', () {
      expect(parseCoordinates('95, 125'), isNull);
      expect(parseCoordinates('hello'), isNull);
      expect(parseCoordinates(''), isNull);
      expect(validCoordinates(9.1, 125.5), isTrue);
      expect(validCoordinates(-91, 0), isFalse);
    });
  });

  test('listing options expose room-type keys for filtering', () {
    final options = ListingOptions.fromJson({
      'room_types': [
        {'label': 'Dormitory Bed', 'key': 'dormitory', 'unit': 'bed'},
      ],
      'features': {'amenity': ['Wi-Fi']},
      'conflicting_rules': [['Curfew', 'No Curfew']],
    });
    expect(options.roomType('dormitory bed')?.key, 'dormitory');
    expect(options.roomType('dormitory bed')?.isBed, isTrue);
    expect(options.conflictingRules.single, ['Curfew', 'No Curfew']);
  });

  testWidgets('listing card shows readable price, availability, and room types', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ListingCard(house: BoardingHouse.fromJson(_listingJson()), onView: () {}, onSave: () {})),
    ));
    expect(find.text('Riverside Dormitory'), findsOneWidget);
    expect(find.text('1 room + 4 beds available'), findsOneWidget);
    expect(find.textContaining('Dormitory Bed, Private Room'), findsOneWidget);
    expect(find.text('View details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inquiry card names the boarding house and room type', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: InquiryCard(
          forOwner: true,
          onOpen: () {},
          inquiry: const {
            'id': 1,
            'house_name': 'Hilltop House',
            'room_type': 'Private Room',
            'renter_name': 'Ana Cruz',
            'created_at': '2026-11-20T08:00:00Z',
            'status': 'open',
            'status_label': 'New',
            'unread': true,
            'last_message_preview': 'Is it available?',
          },
        ),
      ),
    ));
    expect(find.textContaining('Hilltop House', findRichText: true), findsOneWidget);
    expect(find.textContaining('Private Room', findRichText: true), findsOneWidget);
    expect(find.textContaining('Ana Cruz', findRichText: true), findsOneWidget);
    expect(find.text('Unread'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
  });
}
