import 'package:alzheimers_care/core/location/location_backlog.dart';
import 'package:alzheimers_care/core/location/location_consent.dart';
import 'package:alzheimers_care/core/location/location_tracker.dart';
import 'package:alzheimers_care/core/repositories/care_repository.dart';
import 'package:alzheimers_care/core/storage/private_list.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Secure storage has no test replacement here, so it never answers. This is in
// its own file because storage tasks share one queue.

class _FakeServer implements CareRepository {
  bool offline = true;
  int attempts = 0;
  int sent = 0;

  @override
  Future<int> recordLocation({
    required double latitude,
    required double longitude,
    required double accuracyMeters,
    required DateTime observedAt,
    required int? batteryLevel,
    required String idempotencyKey,
  }) async {
    attempts++;
    if (offline) throw StateError('No internet');
    sent++;
    return 300;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Not available in this test');
}

Position _position(int minute) => Position(
  latitude: 28.5,
  longitude: 77.2,
  timestamp: DateTime.now().add(Duration(minutes: minute)),
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  testWidgets('stuck storage does not block live location or withdrawing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const battery = MethodChannel('dev.fluttercommunity.plus/battery');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      battery,
      (_) async => 50,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        battery,
        null,
      ),
    );

    final server = _FakeServer();
    final tracker = LocationTracker(server, backlog: LocationBacklog('ann'));
    await tracker.send(_position(-10));
    expect(server.attempts, 1);

    // The failed location is still waiting for storage.
    server.offline = false;
    await tracker.send(_position(0));
    expect(server.sent, 1);
    await tracker.stop();

    final consent = LocationConsentNotifier('ann');
    await tester.pump();
    await consent.withdraw();
    expect(consent.state, isFalse);

    // Each storage task gives up, so later ones can run.
    var finished = false;
    PrivateList.clearAll().then((_) => finished = true);
    for (var i = 0; i < 10; i++) {
      await tester.pump(PrivateList.taskTimeout);
    }
    expect(finished, isTrue);
  });
}
