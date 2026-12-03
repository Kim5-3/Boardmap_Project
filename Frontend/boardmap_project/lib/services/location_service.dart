import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';

import 'location_service_stub.dart'
    if (dart.library.html) 'location_service_web.dart' as platform;
import 'location_position.dart';

export 'location_position.dart';

/// Reads the device position on web and Android, asking for permission when
/// needed, and reports why it failed instead of returning nothing.
Future<BoardMapLocationResult> getBoardMapPosition() async {
  if (kIsWeb && platform.isInsecureWebContext()) {
    return const BoardMapLocationResult.failed(LocationFailure.insecureContext);
  }
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const BoardMapLocationResult.failed(LocationFailure.servicesOff);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      return const BoardMapLocationResult.failed(LocationFailure.denied);
    }
    if (permission == LocationPermission.deniedForever) {
      return const BoardMapLocationResult.failed(LocationFailure.deniedForever);
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return BoardMapLocationResult.found(BoardMapPosition(position.latitude, position.longitude));
  } on LocationServiceDisabledException {
    return const BoardMapLocationResult.failed(LocationFailure.servicesOff);
  } on PermissionDeniedException {
    return const BoardMapLocationResult.failed(LocationFailure.denied);
  } on TimeoutException {
    return const BoardMapLocationResult.failed(LocationFailure.timeout);
  } catch (_) {
    // On Windows, Chrome reports "position unavailable" when Windows location is off.
    return const BoardMapLocationResult.failed(LocationFailure.unavailable);
  }
}

/// Opens the phone's settings screen that can fix [failure], when there is one.
Future<void> openLocationSettingsFor(LocationFailure failure) async {
  if (kIsWeb) return;
  if (failure == LocationFailure.servicesOff) {
    await Geolocator.openLocationSettings();
  } else if (failure == LocationFailure.deniedForever) {
    await Geolocator.openAppSettings();
  }
}

bool canOpenLocationSettingsFor(LocationFailure failure) =>
    !kIsWeb && (failure == LocationFailure.servicesOff || failure == LocationFailure.deniedForever);

void openBoardMapDirections(double fromLat, double fromLng, double toLat, double toLng) =>
    platform.openBoardMapDirections(fromLat, fromLng, toLat, toLng);

void openExternalUrl(String url) => platform.openExternalUrl(url);
