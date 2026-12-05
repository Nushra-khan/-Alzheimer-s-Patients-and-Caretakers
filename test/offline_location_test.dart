import 'dart:async';

import 'package:alzheimers_care/app/router.dart';
import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/location/location_backlog.dart';
import 'package:alzheimers_care/core/location/location_consent.dart';
import 'package:alzheimers_care/core/location/location_tracker.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:alzheimers_care/core/repositories/care_repository.dart';
import 'package:alzheimers_care/core/sos/sos_text.dart';
import 'package:alzheimers_care/core/storage/private_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeServer implements CareRepository {
  bool offline = false;
  bool sharingOff = false;
  Completer<void>? hangUpload;
  final current = <String>[];
  final batches = <List<UnsentLocation>>[];

  List<UnsentLocation> get past => [for (final batch in batches) ...batch];

  @override
  Future<int> recordLocation({
    required double latitude,
    required double longitude,
    required double accuracyMeters,
    required DateTime observedAt,
    required int? batteryLevel,
    required String idempotencyKey,
  }) async {
    if (offline) throw StateError('No internet');
    if (sharingOff) throw const LocationSharingOffException();
    current.add(idempotencyKey);
    return 300;
  }

  @override
  Future<bool> recordPastLocations(List<UnsentLocation> locations) async {
    if (offline) throw StateError('No internet');
    batches.add(locations);
    await hangUpload?.future;
    return !sharingOff;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Not available in this test');
}

/// Loads the patient, but nothing else except contacts.
class _ContactsServer extends _FakeServer {
  List<EmergencyContact>? contacts;

  Future<T> _fail<T>() async => throw StateError('Not available');

  @override
  Future<String> resolveAccessiblePatientId() async =>
      offline ? throw StateError('No internet') : 'patient-1';

  @override
  Future<PatientModel> loadPatient(String patientId) async => PatientModel(
    id: patientId,
    name: 'Ann',
    dateOfBirth: DateTime(1950),
    photoUrl: '',
    batteryLevel: 50,
    isDeviceOnline: true,
    locationSharingEnabled: false,
    lastSyncTime: null,
    safeZoneStatus: SafeZoneStatus.unknown,
    lastKnownLocationName: '',
  );

  @override
  Future<List<EmergencyContact>> loadEmergencyContacts(
    String patientId,
  ) async => contacts ?? await _fail();

  @override
  Future<List<DoseInstance>> loadTodayDoses(String patientId, DateTime day) =>
      _fail();

  @override
  Future<List<AlertModel>> loadAlerts(String patientId) => _fail();

  @override
  Future<List<RoutineItem>> loadRoutines(String patientId) => _fail();

  @override
  Future<List<CaregiverModel>> loadCaregivers(String patientId) => _fail();

  @override
  Future<LocationStatus> loadLocationStatus(String patientId) => _fail();

  @override
  Future<List<MedicationModel>> loadMedications(String patientId) => _fail();

  @override
  Future<PatientDetails> loadPatientDetails(String patientId) => _fail();

  @override
  Future<CaregiverModel> loadCurrentCaregiver() => _fail();
}

class _SignedIn extends SessionNotifier {
  _SignedIn(UserRole role) {
    state = AppSession.authenticated(role, userId: 'ann', generation: 1);
  }
}

final _noon = DateTime.utc(2026, 12, 1, 12);

UnsentLocation _at(int minute, {double latitude = 28.5}) => UnsentLocation(
  latitude: latitude,
  longitude: 77.2,
  accuracyMeters: 10,
  observedAt: _noon.add(Duration(minutes: minute)),
  idempotencyKey: 'location:$minute:$latitude',
);

Position _position(DateTime time) => Position(
  latitude: 28.5,
  longitude: 77.2,
  timestamp: time,
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

PatientLocation _location(DateTime time, {double accuracy = 12.2}) =>
    PatientLocation(
      latitude: 28.5355161,
      longitude: 77.3910265,
      accuracyMeters: accuracy,
      observedAt: time,
    );

Future<List<JsonMap>> _unsent(String userId) =>
    PrivateList(PrivateList.unsentLocations, userId).read();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeServer server;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    server = _FakeServer();
  });

  group('SOS text', () {
    final now = DateTime(2026, 12, 1, 19, 45);

    String text(PatientLocation? location, {bool include = true}) =>
        buildSosText(
          name: 'Asha',
          includeLocation: include,
          location: location,
          now: now,
        );

    test('never includes a location without agreement', () {
      final result = text(_location(now), include: false);
      expect(result, isNot(contains('maps')));
      expect(result, isNot(contains('location')));
    });

    test('includes a map link, time and accuracy', () {
      final result = text(_location(now.subtract(const Duration(minutes: 3))));
      expect(
        result,
        endsWith(
          'My location (1 Dec, 7:42 PM, within about 13 m): '
          'https://maps.google.com/?q=28.53552,77.39103',
        ),
      );
    });

    test('says when the location is old, wrong or missing', () {
      for (final difference in const [
        Duration(hours: -3),
        Duration(hours: 1),
      ]) {
        expect(
          text(_location(now.add(difference))),
          contains('OLD LOCATION, I may have moved'),
        );
      }
      expect(text(null), contains('My location is not available.'));
    });

    test('leaves out the name when it is not known', () {
      final result = buildSosText(
        name: '',
        includeLocation: false,
        location: null,
        now: now,
      );
      expect(result, isNot(contains('This is')));
    });
  });

  group('finding a location', () {
    testWidgets('slow GPS does not hold up the text', (tester) async {
      final gps = Completer<PatientLocation?>();
      final old = _location(DateTime.now().subtract(const Duration(hours: 2)));
      final finder = SosLocationFinder(
        current: () => gps.future,
        lastKnown: () async => old,
      );
      PatientLocation? result;
      unawaited(finder.find().then((value) => result = value));
      await tester.pump(SosLocationFinder.maxWait);
      await tester.pump();
      expect(result, same(old));

      // It keeps looking, so opening the text again uses the new location.
      final fresh = _location(DateTime.now());
      gps.complete(fresh);
      await tester.pump();
      expect(await finder.find(), same(fresh));
    });

    testWidgets('errors give no location', (tester) async {
      final finder = SosLocationFinder(
        current: () => throw StateError('no permission'),
        lastKnown: () => throw StateError('no permission'),
      );
      expect(await finder.find(), isNull);
    });

    testWidgets('an older GPS result does not replace a newer one', (
      tester,
    ) async {
      final newer = _location(
        DateTime.now().subtract(const Duration(minutes: 10)),
      );
      final finder = SosLocationFinder(
        current: () async =>
            _location(DateTime.now().subtract(const Duration(hours: 1))),
        lastKnown: () async => newer,
      );
      expect(await finder.find(), same(newer));
    });
  });

  group('locations saved while offline', () {
    LocationBacklog backlog({int minute = 60, String user = 'ann'}) =>
        LocationBacklog(user, now: () => _noon.add(Duration(minutes: minute)));

    test('keeps points 5 minutes or 100 m apart', () async {
      final saved = backlog();
      await saved.add(_at(0));
      await saved.add(_at(1));
      await saved.add(_at(2, latitude: 28.502));
      await saved.add(_at(8, latitude: 28.502));
      await saved.upload(server);

      expect(server.past.map((point) => point.observedAt.minute), [0, 2, 8]);
      expect(await _unsent('ann'), isEmpty);
    });

    test('deletes points after 12 hours and has a limit', () async {
      await backlog(minute: 0).add(_at(0));
      await backlog(minute: 13 * 60).upload(server);
      expect(server.batches, isEmpty);
      expect(await _unsent('ann'), isEmpty);

      final saved = backlog(minute: 600);
      for (var i = 0; i < LocationBacklog.maxLocations + 5; i++) {
        await saved.add(_at(i, latitude: 20 + i * 0.01));
      }
      expect(await _unsent('ann'), hasLength(LocationBacklog.maxLocations));

      await saved.upload(server);
      expect(server.past, hasLength(LocationBacklog.maxLocations));
      expect(
        server.batches.every(
          (batch) => batch.length <= LocationBacklog.batchSize,
        ),
        isTrue,
      );
      expect(server.past.first.idempotencyKey, startsWith('location:5:'));
    });

    test(
      'keeps points if uploading fails, or deletes them if sharing is off',
      () async {
        final saved = backlog();
        await saved.add(_at(0));
        server.offline = true;
        await saved.upload(server);
        expect(await _unsent('ann'), hasLength(1));

        server
          ..offline = false
          ..sharingOff = true;
        await saved.upload(server);
        expect(await _unsent('ann'), isEmpty);
      },
    );

    test('keeps a point added during an upload', () async {
      final saved = backlog();
      await saved.add(_at(0));
      final hang = server.hangUpload = Completer<void>();
      final upload = saved.upload(server);
      await pumpEventQueue();
      await saved.add(_at(10));
      hang.complete();
      await upload;
      expect(server.past.map((point) => point.observedAt.minute), [0, 10]);
    });

    test('another account cannot read or send them', () async {
      await backlog().add(_at(0));
      await backlog(user: 'ben').upload(server);
      expect(server.batches, isEmpty);
      expect(await _unsent('ben'), isEmpty);
    });

    test('nothing can be saved or sent after they are deleted', () async {
      final saved = backlog();
      await saved.add(_at(0));
      final late = saved.add(_at(10));
      await PrivateList.clearAll();
      await late;
      await saved.add(_at(20));
      await saved.upload(server);
      expect(await _unsent('ann'), isEmpty);
      expect(server.batches, isEmpty);
    });

    test(
      'withdrawing agreement deletes them, and agreeing again works',
      () async {
        final consent = LocationConsentNotifier('ann');
        await consent.accept();
        await backlog().add(_at(0));
        await consent.withdraw();
        expect(await _unsent('ann'), isEmpty);

        await consent.accept();
        await backlog().add(_at(10));
        // Agreeing again when already agreed must not delete anything.
        await consent.accept();
        expect(await _unsent('ann'), hasLength(1));
      },
    );

    test('agreement to SOS texts is separate', () async {
      await backlog().add(_at(0));
      final texts = SosTextConsentNotifier('ann');
      await texts.accept();
      await texts.withdraw();
      expect(await _unsent('ann'), hasLength(1));

      await texts.accept();
      final sharing = LocationConsentNotifier('ann');
      await pumpEventQueue();
      expect(sharing.state, isFalse);
    });

    test('the older agreement does not cover saving locations', () async {
      SharedPreferences.setMockInitialValues({'location_consent_v1_ann': true});
      final consent = LocationConsentNotifier('ann');
      await pumpEventQueue();
      expect(consent.state, isFalse);
    });

    test('the tracker saves failed points and sends them later', () async {
      final tracker = LocationTracker(server, backlog: LocationBacklog('ann'));
      final time = DateTime.now().subtract(const Duration(minutes: 20));
      server.offline = true;
      await tracker.send(_position(time));
      expect(await _unsent('ann'), hasLength(1));

      server.offline = false;
      await tracker.send(_position(DateTime.now()));
      await pumpEventQueue();
      expect(server.current, hasLength(1));
      // The same key as the first try, so it cannot be added twice.
      expect(
        server.past.single.idempotencyKey,
        'location:${time.microsecondsSinceEpoch}:28.5:77.2',
      );
      expect(await _unsent('ann'), isEmpty);
      await tracker.stop();
    });

    test('turning sharing off elsewhere deletes saved points', () async {
      final tracker = LocationTracker(server, backlog: LocationBacklog('ann'));
      server.offline = true;
      await tracker.send(
        _position(DateTime.now().subtract(const Duration(minutes: 20))),
      );
      server
        ..offline = false
        ..sharingOff = true;
      await tracker.send(_position(DateTime.now()));
      expect(await _unsent('ann'), isEmpty);
      expect(server.batches, isEmpty);
      await tracker.stop();
    });
  });

  group('saved contacts', () {
    final contact = EmergencyContact(
      id: 'c1',
      name: 'Ravi',
      phone: '+91 90000 00000',
      relationship: 'Son',
      priority: 1,
    );

    test('use private storage, are per account, and can be emptied', () async {
      await SavedContacts('ann').save([contact]);
      expect((await SavedContacts('ann').read()).single.phone, contact.phone);
      expect(await SavedContacts('ben').read(), isEmpty);
      final plain = await SharedPreferences.getInstance();
      expect(plain.getKeys(), isEmpty);

      await SavedContacts('ann').save([]);
      expect(await SavedContacts('ann').read(), isEmpty);
    });

    test('signing out deletes contacts and locations', () async {
      final session = SessionNotifier()
        ..establishAuthenticatedSession(UserRole.patient);
      final slowLoad = SavedContacts('ann');
      await slowLoad.save([contact]);
      await LocationBacklog('ann', now: () => _noon).add(_at(0));

      await session.signOut();
      // Contacts that finish loading after sign-out must not be saved again.
      await slowLoad.save([contact]);

      expect(await SavedContacts('ann').read(), isEmpty);
      expect(await _unsent('ann'), isEmpty);
      session.dispose();
    });

    Future<List<EmergencyContact>> openApp(
      _ContactsServer contactsServer, {
      UserRole role = UserRole.patient,
    }) async {
      final container = ProviderContainer(
        overrides: [
          careRepositoryProvider.overrideWithValue(contactsServer),
          sessionProvider.overrideWith((ref) => _SignedIn(role)),
        ],
      );
      addTearDown(container.dispose);
      try {
        await container.read(careBootstrapProvider.future);
      } catch (_) {
        // Expected while offline.
      }
      await pumpEventQueue();
      return container.read(emergencyContactsProvider);
    }

    test('are used when the patient opens Memora offline', () async {
      final contactsServer = _ContactsServer()..contacts = [contact];
      await openApp(contactsServer);

      contactsServer.offline = true;
      expect((await openApp(contactsServer)).single.phone, contact.phone);

      // Failing to load contacts is not the same as having none.
      contactsServer
        ..offline = false
        ..contacts = null;
      expect(await openApp(contactsServer), hasLength(1));
      expect(await SavedContacts('ann').read(), hasLength(1));

      // Contacts removed on the server are removed from the phone.
      contactsServer.contacts = [];
      expect(await openApp(contactsServer), isEmpty);
      expect(await SavedContacts('ann').read(), isEmpty);
    });

    test('are not saved on a caregiver phone', () async {
      final contactsServer = _ContactsServer()..contacts = [contact];
      final shown = await openApp(contactsServer, role: UserRole.caregiver);
      expect(shown, hasLength(1));
      expect(await SavedContacts('ann').read(), isEmpty);
    });

    test('unreadable data is ignored', () async {
      FlutterSecureStorage.setMockInitialValues({
        PrivateList.emergencyContacts: 'not valid',
      });
      expect(await SavedContacts('ann').read(), isEmpty);
    });
  });

  group('screens', () {
    const launcher = 'plugins.flutter.io/url_launcher';

    Future<ProviderContainer> open(
      WidgetTester tester,
      String path, {
      double textScale = 1,
      SosLocationFinder? finder,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 780);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final container = ProviderContainer(
        overrides: [
          if (finder != null)
            sosLocationFinderProvider.overrideWithValue(finder),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(sessionProvider.notifier)
          .establishAuthenticatedSession(UserRole.patient);
      final router = container.read(appRouterProvider)..go(path);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return container;
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets('SOS text location is off until agreed (${scale}x text)', (
        tester,
      ) async {
        final container = await open(
          tester,
          '/patient/settings',
          textScale: scale,
        );
        final title = find.text('Add location to SOS texts');
        await tester.scrollUntilVisible(
          title,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(title), alignment: 0.3);
        await tester.pump(const Duration(milliseconds: 500));
        expect(container.read(sosTextConsentProvider), isFalse);
        expect(container.read(sosLocationFinderProvider), isNull);

        await tester.tap(title);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Add your location to SOS texts?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Not now'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(container.read(sosTextConsentProvider), isFalse);
      });
    }

    testWidgets('waits briefly, then opens a text with the location', (
      tester,
    ) async {
      final opened = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(launcher),
        (call) async {
          if (call.method == 'launch') {
            opened.add((call.arguments as Map)['url'] as String);
          }
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(launcher),
          null,
        ),
      );
      final gps = Completer<PatientLocation?>();
      final container = await open(
        tester,
        '/patient/sos',
        finder: SosLocationFinder(
          current: () => gps.future,
          lastKnown: () async => null,
        ),
      );
      await container.read(sosTextConsentProvider.notifier).accept();
      await tester.tap(find.byIcon(Icons.touch_app_rounded));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      final button = find.text('Also text my contacts');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Finding your location...'), findsOneWidget);
      expect(opened, isEmpty);

      gps.complete(_location(DateTime.now()));
      await tester.pump();
      await tester.pump();
      expect(opened.single, startsWith('sms:'));
      expect(
        Uri.decodeComponent(opened.single),
        contains('https://maps.google.com/?q=28.53552,77.39103'),
      );
      expect(button, findsOneWidget);
    });
  });
}
