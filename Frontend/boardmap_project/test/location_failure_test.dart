import 'package:boardmap_project/services/location_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every location failure has a specific message on web and on Android', () {
    for (final failure in LocationFailure.values) {
      for (final web in [true, false]) {
        final message = locationFailureMessage(failure, web: web);
        expect(message, isNotEmpty);
        expect(message, isNot(contains('Allow browser location access and try again')));
      }
    }
  });

  test('messages name the real cause', () {
    expect(locationFailureMessage(LocationFailure.insecureContext, web: true), contains('localhost'));
    expect(locationFailureMessage(LocationFailure.servicesOff, web: true), contains('Windows'));
    expect(locationFailureMessage(LocationFailure.servicesOff, web: false), contains('phone'));
    expect(locationFailureMessage(LocationFailure.deniedForever, web: false), contains('Settings'));
    expect(locationFailureMessage(LocationFailure.denied, web: true), contains('address bar'));
  });

  test('a result carries either a position or a failure', () {
    const ok = BoardMapLocationResult.found(BoardMapPosition(9.1, 125.5));
    const failed = BoardMapLocationResult.failed(LocationFailure.timeout);
    expect(ok.position, isNotNull);
    expect(ok.failure, isNull);
    expect(failed.position, isNull);
    expect(failed.failure, LocationFailure.timeout);
  });
}
