// Renders key screens to PNG files for visual design review.
//
// Skipped by default. Generate with:
//   flutter test test/design_screenshots_test.dart --update-goldens \
//     --dart-define=SCREENSHOTS=true --dart-define=SHOT_DIR=after
// Images are written to <repo>/design_screenshots/<SHOT_DIR>/ (git-ignored).
// Real Roboto and Material Icons fonts are loaded from the Flutter SDK so text is legible;
// network images and map tiles are not loaded in tests and show their placeholders.
import 'dart:io';

import 'package:boardmap_project/boardmap_theme.dart';
import 'package:boardmap_project/models/boarding_house.dart';
import 'package:boardmap_project/screens/admin_home_screen.dart';
import 'package:boardmap_project/screens/inquiry_screens.dart';
import 'package:boardmap_project/screens/issue_reports_screen.dart';
import 'package:boardmap_project/screens/landing_screen.dart';
import 'package:boardmap_project/screens/listing_form_screen.dart';
import 'package:boardmap_project/screens/location_picker_screen.dart';
import 'package:boardmap_project/screens/report_form_screen.dart';
import 'package:boardmap_project/screens/login_screen.dart';
import 'package:boardmap_project/screens/owner_home_screen.dart';
import 'package:boardmap_project/screens/renter_home_screen.dart';
import 'package:boardmap_project/services/api_service.dart';
import 'package:boardmap_project/widgets/listing_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/mock_api.dart';

const _enabled = bool.fromEnvironment('SCREENSHOTS');
const _dir = String.fromEnvironment('SHOT_DIR', defaultValue: 'after');
// Render every screen in dark mode (for contrast review).
const _allDark = bool.fromEnvironment('DARK');

const _phone = Size(390, 844);
const _tablet = Size(820, 1180);
const _desktop = Size(1440, 900);

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> bytes(String name) async => ByteData.sublistView(await File('$dir/$name').readAsBytes());
  // Also register Roboto under the test framework's fallback family names, so text styles
  // without an explicit family render legibly instead of as placeholder boxes.
  for (final family in ['Roboto', 'FlutterTest', 'Ahem']) {
    final loader = FontLoader(family);
    for (final weight in ['regular', 'medium', 'bold', 'black', 'light']) {
      final file = File('$dir/roboto-$weight.ttf');
      if (file.existsSync()) loader.addFont(bytes('roboto-$weight.ttf'));
    }
    await loader.load();
  }
  await (FontLoader('MaterialIcons')..addFont(bytes('materialicons-regular.otf'))).load();
}

Future<void> _shot(
  WidgetTester tester,
  String name,
  Size size,
  Widget home, {
  Future<void> Function()? before,
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: BoardMapTheme.light(),
      darkTheme: BoardMapTheme.dark(),
      themeMode: _allDark ? ThemeMode.dark : mode,
      home: home,
    ));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
    if (before != null) await before();
    await tester.pump(const Duration(milliseconds: 400));
    // Render real shadows instead of the test framework's solid outlines, then restore.
    debugDisableShadows = false;
    for (final view in tester.binding.renderViews) {
      view.markNeedsPaint();
    }
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../../design_screenshots/$_dir/$name.png'),
    );
    debugDisableShadows = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, mockApi);
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    // The map's native tile cache asks path_provider for a folder; tests run without plugins.
    final cache = Directory.systemTemp.createTempSync('boardmap_tiles');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
  });

  final owner = {'id': 3, 'role': 'owner', 'full_name': 'Maria Santos', 'email': 'owner@example.com'};
  final renter = {'id': 5, 'role': 'renter', 'full_name': 'Ana Cruz', 'email': 'ana@example.com'};
  final admin = {'id': 1, 'role': 'admin', 'full_name': 'Admin', 'email': 'admin@example.com'};

  for (final (label, size) in [('phone', _phone), ('tablet', _tablet), ('desktop', _desktop)]) {
    testWidgets('landing $label', (t) => _shot(t, 'landing_$label', size, const LandingScreen()), skip: !_enabled);
    testWidgets('login $label', (t) => _shot(t, 'login_$label', size, const LoginScreen()), skip: !_enabled);
    testWidgets('renter home $label', (t) async {
      BoardMapApi.instance.user = renter;
      await _shot(t, 'renter_home_$label', size, const RenterHomeScreen());
    }, skip: !_enabled);
    testWidgets('renter map $label', (t) async {
      BoardMapApi.instance.user = renter;
      await _shot(t, 'renter_map_$label', size, const RenterHomeScreen(), before: () async {
        await t.tap(find.text('Explore map').first);
        await t.pump(const Duration(milliseconds: 600));
      });
    }, skip: !_enabled);
    testWidgets('listing details $label', (t) async {
      BoardMapApi.instance.user = renter;
      await _shot(t, 'details_$label', size, Builder(builder: (context) => Scaffold(
        body: Center(child: FilledButton(
          onPressed: () => showListingDetails(context, BoardingHouse.fromJson(mockListing)),
          child: const Text('open'),
        )),
      )), before: () async {
        await t.tap(find.text('open'));
        await t.pump(const Duration(milliseconds: 600));
      });
    }, skip: !_enabled);
    testWidgets('owner dashboard $label', (t) async {
      BoardMapApi.instance.user = owner;
      await _shot(t, 'owner_dashboard_$label', size, const OwnerHomeScreen());
    }, skip: !_enabled);
    testWidgets('owner inquiries $label', (t) async {
      BoardMapApi.instance.user = owner;
      await _shot(t, 'owner_inquiries_$label', size, const Scaffold(body: OwnerInquiriesPage()));
    }, skip: !_enabled);
    testWidgets('listing form $label', (t) async {
      BoardMapApi.instance.user = owner;
      await _shot(t, 'listing_form_rooms_$label', size, const ListingFormScreen(houseId: 7), before: () async {
        await t.tap(find.text('Rooms & pricing').first);
        await t.pump(const Duration(milliseconds: 400));
      });
    }, skip: !_enabled);
    testWidgets('admin $label', (t) async {
      BoardMapApi.instance.user = admin;
      await _shot(t, 'admin_$label', size, const AdminHomeScreen());
    }, skip: !_enabled);
  }
  for (final (label, size) in [('phone', _phone), ('desktop', _desktop)]) {
    for (final (page, nav) in [('saved', 3), ('for_you', 2), ('profile', 5), ('settings', 6)]) {
      testWidgets('renter $page $label', (t) async {
        BoardMapApi.instance.user = renter;
        await _shot(t, 'renter_${page}_$label', size, RenterHomeScreen(initialNav: nav));
      }, skip: !_enabled);
    }
    for (final (page, nav) in [('analytics', 5), ('profile', 4), ('notifications', 3)]) {
      testWidgets('owner $page $label', (t) async {
        BoardMapApi.instance.user = owner;
        await _shot(t, 'owner_${page}_$label', size, OwnerHomeScreen(initialNav: nav));
      }, skip: !_enabled);
    }
    testWidgets('inquiry thread $label', (t) async {
      BoardMapApi.instance.user = owner;
      await _shot(t, 'inquiry_thread_$label', size, const InquiryThreadScreen(inquiryId: 1));
    }, skip: !_enabled);
    testWidgets('report form $label', (t) async {
      BoardMapApi.instance.user = renter;
      await _shot(t, 'report_form_$label', size, const ReportFormScreen());
    }, skip: !_enabled);
    testWidgets('location picker $label', (t) async {
      await _shot(t, 'location_picker_$label', size, const LocationPickerScreen());
    }, skip: !_enabled);
  }
  for (final (label, size) in [('phone', _phone), ('desktop', _desktop)]) {
    testWidgets('register $label', (t) => _shot(t, 'register_$label', size, const LoginScreen(startInRegister: true)), skip: !_enabled);
    testWidgets('register form $label', (t) => _shot(t, 'register_form_$label', size, const LoginScreen(startInRegister: true),
        before: () async {
          await t.tap(find.text('Renter'));
          await t.pump();
          await t.ensureVisible(find.text('Continue to sign up'));
          await t.tap(find.text('Continue to sign up'));
          await t.pump(const Duration(milliseconds: 300));
        }), skip: !_enabled);
    testWidgets('my reports $label', (t) async {
      BoardMapApi.instance.user = renter;
      await _shot(t, 'my_reports_$label', size, const MyIssueReportsScreen());
    }, skip: !_enabled);
    testWidgets('admin reports $label', (t) async {
      BoardMapApi.instance.user = admin;
      await _shot(t, 'admin_reports_$label', size, const AdminIssueReportsScreen());
    }, skip: !_enabled);
  }
  testWidgets('renter home dark desktop', (t) async {
    BoardMapApi.instance.user = renter;
    await _shot(t, 'renter_home_dark_desktop', _desktop, const RenterHomeScreen(), mode: ThemeMode.dark);
  }, skip: !_enabled);
}
