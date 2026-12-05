import 'package:alzheimers_care/app/app_chrome.dart';
import 'package:alzheimers_care/app/router.dart';
import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/location/location_consent.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:alzheimers_care/core/repositories/care_repository.dart';
import 'package:alzheimers_care/features/auth/choose_role_screen.dart';
import 'package:alzheimers_care/features/patient/location_disclosure.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepository implements CareRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<Object?>.error(StateError('Not used in this test'));
}

Future<GoRouter> _openApp(
  WidgetTester tester, {
  UserRole? role,
  required String path,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  if (role != null) {
    container
        .read(sessionProvider.notifier)
        .establishAuthenticatedSession(role);
  }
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
  await _settle(tester);
  return router;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

String _path(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final weight in [
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold',
    ]) {
      inter.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
    }
    await inter.load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    // Each test loads its own pages instead of waiting on an earlier test.
    rootBundle.clear();
  });

  group('header profile picture', () {
    testWidgets('opens the caregiver profile', (tester) async {
      final router = await _openApp(
        tester,
        role: UserRole.caregiver,
        path: '/caregiver/dashboard',
      );
      final button = find.byTooltip('My profile');
      expect(
        find.descendant(of: find.byType(TabHeader), matching: button),
        findsOneWidget,
      );
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await _settle(tester);
      expect(_path(router), '/caregiver/profile');
    });

    testWidgets('opens the patient profile', (tester) async {
      final router = await _openApp(
        tester,
        role: UserRole.patient,
        path: '/patient/today',
      );
      await tester.tap(find.byTooltip('My profile'));
      await _settle(tester);
      expect(_path(router), '/patient/profile-details');
    });
  });

  group('legal pages', () {
    for (final (path, heading) in [
      ('/legal/privacy', 'Memora Privacy Policy'),
      ('/legal/terms', 'Memora Terms of Use'),
    ]) {
      for (final textScale in [1.0, 2.0]) {
        testWidgets('$path opens before login at ${textScale}x text', (
          tester,
        ) async {
          final router = await _openApp(
            tester,
            path: path,
            textScale: textScale,
          );
          expect(_path(router), path);
          expect(find.text(heading), findsOneWidget);
          // No publisher details in tests, so it must say it is a draft.
          expect(find.textContaining('Draft for testing'), findsOneWidget);
          expect(find.textContaining('{{'), findsNothing);
        });
      }
    }

    testWidgets('Profile and Settings link to both documents', (tester) async {
      for (final (role, path) in [
        (UserRole.caregiver, '/caregiver/profile'),
        (UserRole.patient, '/patient/settings'),
      ]) {
        final router = await _openApp(tester, role: role, path: path);
        await tester.scrollUntilVisible(
          find.text('Privacy policy'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.scrollUntilVisible(
          find.text('Terms of use'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
        await _settle(tester);
        await tester.tap(find.text('Terms of use'));
        await _settle(tester);
        expect(_path(router), '/legal/terms');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('agreement when creating an account', () {
    testWidgets('sign-up needs the box to be ticked', (tester) async {
      await _openApp(tester, path: '/signup');
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      final signUp = find.widgetWithText(FilledButton, 'Sign up');
      await tester.ensureVisible(signUp);
      await tester.tap(signUp);
      await tester.pump();
      expect(find.text('Tick the box to create an account'), findsOneWidget);
    });

    testWidgets('a new Google account needs it too', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ChooseRoleScreen(),
          ),
        ),
      );
      final continueButton = find.widgetWithText(FilledButton, 'Continue');
      bool enabled() =>
          tester.widget<FilledButton>(continueButton).onPressed != null;

      await tester.tap(find.text('I am the patient'));
      await tester.pump();
      expect(enabled(), isFalse);
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(enabled(), isTrue);
    });
  });

  group('location consent', () {
    test('is off until agreed, is saved, and can be withdrawn', () async {
      final first = LocationConsentNotifier('user-1');
      await pumpEventQueue();
      expect(first.state, isFalse);
      await first.accept();
      expect(first.state, isTrue);

      final reopened = LocationConsentNotifier('user-1');
      await pumpEventQueue();
      expect(reopened.state, isTrue);
      await reopened.withdraw();

      final afterWithdrawal = LocationConsentNotifier('user-1');
      await pumpEventQueue();
      expect(afterWithdrawal.state, isFalse);
    });

    test('does not carry over to another person on the same phone', () async {
      await LocationConsentNotifier('user-1').accept();
      final other = LocationConsentNotifier('user-2');
      await pumpEventQueue();
      expect(other.state, isFalse);
    });

    testWidgets('no tracking starts without it, even if sharing is on', (
      tester,
    ) async {
      const permissions = MethodChannel('flutter.baseflow.com/geolocator');
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permissions,
        (call) async {
          calls.add(call.method);
          // Location is turned off, so tracking stops after this first check.
          return call.method == 'isLocationServiceEnabled' ? false : null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          permissions,
          null,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          careRepositoryProvider.overrideWithValue(_FakeRepository()),
          patientProvider.overrideWith((ref) => PatientNotifier()),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(sessionProvider.notifier)
          .establishAuthenticatedSession(UserRole.patient);
      expect(container.read(patientProvider).locationSharingEnabled, isTrue);

      final subscription = container.listen(locationTrackerProvider, (_, _) {});
      await tester.pump();
      expect(subscription.read(), isNull);
      expect(calls, isEmpty);

      await container.read(locationConsentProvider.notifier).accept();
      await tester.pump();
      expect(subscription.read(), isNotNull);

      await container.read(locationConsentProvider.notifier).withdraw();
      await tester.pump(const Duration(milliseconds: 100));
      expect(subscription.read(), isNull);
    });

    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        'Android is asked only after "I agree" (${textScale}x text)',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(360, 780);
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          final results = <bool>[];
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () async =>
                          results.add(await agreeToShareLocation(context, ref)),
                      child: const Text('Start'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Start'));
          await _settle(tester);
          expect(
            find.textContaining('in the background or not in use'),
            findsOneWidget,
          );
          await tester.tap(find.text('Not now'));
          await _settle(tester);
          expect(results, [false]);

          // Tapping outside is not agreement either.
          await tester.tap(find.text('Start'));
          await _settle(tester);
          await tester.tapAt(const Offset(5, 5));
          await _settle(tester);
          expect(results, [false, false]);
        },
      );
    }

    testWidgets('Today explains paused sharing without blocking SOS', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          careRepositoryProvider.overrideWithValue(_FakeRepository()),
          patientProvider.overrideWith((ref) => PatientNotifier()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: LocationSharingPausedCard()),
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('Location sharing is paused'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);

      await container.read(locationConsentProvider.notifier).accept();
      await tester.pump();
      expect(find.text('Location sharing is paused'), findsNothing);
    });
  });
}
