// Renders the main screens against a mocked API at phone and desktop widths and fails on
// any layout overflow or exception. This guards responsive layouts without a live backend.
import 'package:boardmap_project/screens/admin_home_screen.dart';
import 'package:boardmap_project/screens/inquiry_screens.dart';
import 'package:boardmap_project/screens/listing_form_screen.dart';
import 'package:boardmap_project/screens/owner_home_screen.dart';
import 'package:boardmap_project/screens/renter_home_screen.dart';
import 'package:boardmap_project/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'support/mock_api.dart';

const _sizes = {'phone': Size(400, 860), 'desktop': Size(1366, 900)};

/// Layout errors are left uncaught on purpose: flutter_test then fails the test and prints
/// the full report, including the widget that overflowed. [reason] documents the checkpoint.
void _expectNoErrors(WidgetTester tester, [String reason = '']) {}

Future<void> _render(WidgetTester tester, Size size, Widget home, {Future<void> Function()? interact}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
    _expectNoErrors(tester, 'initial render');
    if (interact != null) await interact();
    _expectNoErrors(tester, 'after interaction');
    // Dispose screens so periodic timers and debounces are cancelled.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, mockApi);
}

void main() {
  setUp(() => BoardMapApi.instance.user = {'id': 3, 'role': 'owner', 'full_name': 'Maria Santos', 'email': 'owner@example.com'});

  for (final entry in _sizes.entries) {
    testWidgets('owner dashboard, listings, and inquiries render (${entry.key})', (tester) async {
      await _render(tester, entry.value, const OwnerHomeScreen(), interact: () async {
        expect(find.textContaining('Riverside Ladies Dormitory'), findsWidgets);
        expect(find.text('Approved'), findsWidgets);
        expect(find.text('Changes in review'), findsWidgets);
        expect(find.text('2 new inquiries'), findsWidgets);
        await tester.ensureVisible(find.text('2 new inquiries').first);
        await tester.pump();
        await tester.tap(find.text('2 new inquiries').first);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('no new inquiries'), findsOneWidget);
        expect(find.text('Unread'), findsWidgets);
      });
    });

    testWidgets('listing form walks through every step (${entry.key})', (tester) async {
      await _render(tester, entry.value, const ListingFormScreen(houseId: 7), interact: () async {
        expect(find.textContaining('This listing is live'), findsOneWidget);
        // Pending changes prefill the form.
        expect(find.text('Riverside Dorm (renamed)'), findsOneWidget);
        for (var step = 0; step < 6; step++) {
          final next = find.widgetWithText(FilledButton, 'Next');
          await tester.ensureVisible(next);
          await tester.tap(next);
          await tester.pump(const Duration(milliseconds: 400));
          _expectNoErrors(tester, 'step ${step + 1}');
        }
        expect(find.text('Preview: what renters will see'), findsOneWidget);
        expect(find.text('Save changes'), findsWidgets);
      });
    });

    testWidgets('new listing form validates required steps (${entry.key})', (tester) async {
      await _render(tester, entry.value, const ListingFormScreen(), interact: () async {
        final next = find.widgetWithText(FilledButton, 'Next');
        await tester.tap(next);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Enter the boarding house name'), findsWidgets);
        expect(find.textContaining('Choose the property type'), findsWidgets);
      });
    });

    testWidgets('renter home, map, and inquiries render (${entry.key})', (tester) async {
      BoardMapApi.instance.user = {'id': 5, 'role': 'renter', 'full_name': 'Ana Cruz', 'email': 'ana@example.com'};
      await _render(tester, entry.value, const RenterHomeScreen(), interact: () async {
        expect(find.text('View details'), findsWidgets);
        await tester.ensureVisible(find.text('View details').first);
        await tester.pump();
        await tester.tap(find.text('View details').first);
        // Listing details open as a full page.
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Rooms and prices'), findsOneWidget);
        expect(find.text('Estimated move-in cost'), findsOneWidget);
        expect(find.text('Send inquiry'), findsOneWidget);
        await tester.pageBack();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Explore map').first);
        await tester.pump(const Duration(milliseconds: 600));
        _expectNoErrors(tester, 'map tab');
        expect(find.byTooltip('Satellite map'), findsOneWidget);
        await tester.tap(find.byTooltip('Satellite map'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Inquiries').first);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('My inquiries'), findsOneWidget);
      });
    });

    testWidgets('admin dashboard and listing review render (${entry.key})', (tester) async {
      BoardMapApi.instance.user = {'id': 1, 'role': 'admin', 'full_name': 'Admin', 'email': 'admin@example.com'};
      await _render(tester, entry.value, const AdminHomeScreen(), interact: () async {
        expect(find.text('Listing changes to review'), findsOneWidget);
        await tester.tap(find.text('Listings').first);
        await tester.pump(const Duration(milliseconds: 400));
        // Desktop shows a table with Review buttons; phones show tappable cards.
        final review = find.text('Review').evaluate().isNotEmpty
            ? find.text('Review').first
            : find.textContaining('Riverside Ladies Dormitory').first;
        await tester.ensureVisible(review);
        await tester.tap(review);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Changes waiting for review'), findsOneWidget);
        expect(find.textContaining('Proposed: Riverside Dorm (renamed)'), findsOneWidget);
        expect(find.textContaining('Possible duplicate'), findsWidgets);
      });
    });

    testWidgets('inquiry conversation renders with owner actions (${entry.key})', (tester) async {
      await _render(tester, entry.value, const InquiryThreadScreen(inquiryId: 1), interact: () async {
        expect(find.textContaining('Room type: Private Room'), findsOneWidget);
        expect(find.text('Yes, from the 1st.'), findsOneWidget);
        expect(find.text('Accept'), findsOneWidget);
        expect(find.text('Decline'), findsOneWidget);
      });
    });
  }
}
