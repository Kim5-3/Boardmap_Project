class BoardMapPosition {
  const BoardMapPosition(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}

/// Why the device location could not be read.
enum LocationFailure {
  /// GPS / Windows location is switched off for the whole device.
  servicesOff,

  /// The user (or browser) refused permission; asking again may work.
  denied,

  /// Permission is permanently refused; only the settings screen can change it.
  deniedForever,

  /// Browsers share location only on https:// or localhost.
  insecureContext,

  /// No position arrived in time.
  timeout,

  /// The device could not determine a position for another reason.
  unavailable,
}

class BoardMapLocationResult {
  const BoardMapLocationResult.found(BoardMapPosition this.position) : failure = null;
  const BoardMapLocationResult.failed(LocationFailure this.failure) : position = null;

  final BoardMapPosition? position;
  final LocationFailure? failure;
}

/// A message that names the real cause, so the user knows what to change.
String locationFailureMessage(LocationFailure failure, {required bool web}) {
  switch (failure) {
    case LocationFailure.servicesOff:
      return web
          ? 'Location is turned off on this computer. On Windows open Settings > Privacy & security > Location, turn it on, then try again.'
          : 'Location is turned off on your phone. Turn on Location and try again.';
    case LocationFailure.denied:
      return web
          ? 'Location access is blocked. Click the icon at the left of the address bar, allow Location, then try again.'
          : 'BoardMap needs location permission to show distances. Tap the button again and choose Allow.';
    case LocationFailure.deniedForever:
      return web
          ? 'Location access is blocked for this site. Click the icon at the left of the address bar, allow Location, then reload the page.'
          : 'Location permission is off for BoardMap. Open Settings > Apps > BoardMap > Permissions > Location and allow it.';
    case LocationFailure.insecureContext:
      return 'Browsers share your location only on https:// or localhost. Open the app at http://localhost:5000, or pick a landmark on the map instead.';
    case LocationFailure.timeout:
      return 'Finding your location took too long. Move near a window or turn on Wi-Fi, then try again.';
    case LocationFailure.unavailable:
      return 'Your device could not find its location. Try again, or pick a landmark on the map instead.';
  }
}
