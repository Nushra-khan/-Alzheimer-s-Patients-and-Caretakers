import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:alzheimers_care/features/caregiver/dashboard/caregiver_dashboard_screen.dart';
import 'package:alzheimers_care/features/caregiver/location/location_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

PatientLocation _at(double latitude, double longitude) => PatientLocation(
  latitude: latitude,
  longitude: longitude,
  accuracyMeters: 10,
  observedAt: DateTime.now(),
);

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Widget screen = const LocationScreen(),
  List<Override> overrides = const [],
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final container = ProviderContainer(
    overrides: [
      // No safe zone, and no location until the test adds one.
      safeZoneProvider.overrideWith(
        (ref) => SafeZoneNotifier(useDemoData: false),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.lightTheme, home: screen),
    ),
  );
  await tester.pump();
  return container;
}

MapController _controller(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

/// The point is in the middle of the map that is visible above the card.
void _expectShown(WidgetTester tester, double latitude, double longitude) {
  final drawn = _controller(
    tester,
  ).camera.latLngToScreenOffset(LatLng(latitude, longitude));
  final map = tester.getRect(find.byType(FlutterMap));
  final cardTop = tester
      .getTopLeft(
        find.ancestor(
          of: find.text('© OpenStreetMap contributors'),
          matching: find.byType(Card),
        ),
      )
      .dy;
  expect(drawn.dx, closeTo(map.width / 2, 1));
  expect(drawn.dy, closeTo((cardTop - map.top) / 2, 2));
}

void main() {
  testWidgets('the map moves to the first location, then stays put', (
    tester,
  ) async {
    final container = await _open(tester);
    expect(_controller(tester).camera.zoom, 4);

    container.read(patientLocationProvider.notifier).state = _at(19.07, 72.87);
    await tester.pump();
    await tester.pump();
    _expectShown(tester, 19.07, 72.87);
    expect(_controller(tester).camera.zoom, 16);

    // The caregiver looks somewhere else; a new location must not pull the
    // map away.
    _controller(tester).move(const LatLng(19.10, 72.90), 14);
    container.read(patientLocationProvider.notifier).state = _at(19.08, 72.88);
    await tester.pump();
    await tester.pump();
    final center = _controller(tester).camera.center;
    expect(center.latitude, closeTo(19.10, 0.0001));
    expect(center.longitude, closeTo(72.90, 0.0001));
    expect(_controller(tester).camera.zoom, 14);
  });

  testWidgets('the map moves again when the caregiver switches patient', (
    tester,
  ) async {
    final container = await _open(tester);
    container.read(patientLocationProvider.notifier).state = _at(19.07, 72.87);
    await tester.pump();
    await tester.pump();

    final patient = container.read(patientProvider);
    container
        .read(patientProvider.notifier)
        .replace(
          PatientModel(
            id: 'another-patient',
            name: 'Another patient',
            dateOfBirth: patient.dateOfBirth,
            photoUrl: '',
            batteryLevel: 80,
            isDeviceOnline: true,
            locationSharingEnabled: true,
            lastSyncTime: DateTime.now(),
            safeZoneStatus: SafeZoneStatus.unknown,
            lastKnownLocationName: 'Last location',
          ),
        );
    container.read(patientLocationProvider.notifier).state = _at(12.97, 77.59);
    await tester.pump();
    await tester.pump();
    _expectShown(tester, 12.97, 77.59);
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets('a failed load offers Retry, not zone setup (${textScale}x)', (
      tester,
    ) async {
      var loads = 0;
      late final ProviderContainer container;
      container = await _open(
        tester,
        textScale: textScale,
        overrides: [
          careBootstrapProvider.overrideWith((ref) async {
            loads++;
            // Like the real load, finish after waiting for the server.
            await Future<void>.value();
            ref.read(locationLoadFailedProvider.notifier).state = false;
            return CareBootstrapStatus.ready;
          }),
        ],
      );
      container.read(locationLoadFailedProvider.notifier).state = true;
      await tester.pump();

      expect(find.text("Couldn't load location"), findsOneWidget);
      expect(find.text("Couldn't load safe zone"), findsOneWidget);
      expect(find.text('Safe zone not configured'), findsNothing);
      expect(find.text("Use patient's location"), findsNothing);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(map.options.onLongPress, isNull);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(loads, 1);
      expect(find.text('Retry'), findsNothing);
      expect(find.text("Couldn't load location"), findsNothing);
      expect(find.text('Safe zone not configured'), findsOneWidget);
    });
  }

  testWidgets('a saved location stays visible but is marked out of date', (
    tester,
  ) async {
    final container = await _open(tester);
    container.read(patientLocationProvider.notifier).state = _at(19.07, 72.87);
    container.read(locationLoadFailedProvider.notifier).state = true;
    await tester.pump();
    await tester.pump();

    expect(find.text('The map may be out of date.'), findsOneWidget);
    expect(find.byTooltip('Center on patient'), findsOneWidget);
  });

  testWidgets('Home says when the location could not be loaded', (
    tester,
  ) async {
    final container = await _open(
      tester,
      screen: const CaregiverDashboardScreen(),
    );
    container.read(locationLoadFailedProvider.notifier).state = true;
    await tester.pump();

    expect(find.text("Couldn't load location"), findsOneWidget);
    expect(find.text('Safe zone not configured'), findsNothing);
  });
}
