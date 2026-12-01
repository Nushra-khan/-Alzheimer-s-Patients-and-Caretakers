import 'dart:async';

import 'package:alzheimers_care/app/router.dart';
import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:alzheimers_care/core/repositories/care_repository.dart';
import 'package:alzheimers_care/core/sos/sos_outbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that can be offline, lose its reply, or never answer.
class _FakeServer implements CareRepository {
  bool offline = false;
  bool loseReply = false;
  Completer<void>? hangLookup;
  Completer<void>? hangCreate;

  /// Alerts on the server, by SOS key.
  final alerts = <String, String>{};
  final times = <DateTime>[];
  final patientIds = <String>[];
  int createCalls = 0;

  void _checkOnline() {
    if (offline) throw StateError('No internet');
  }

  @override
  Future<String> resolveAccessiblePatientId() async {
    _checkOnline();
    return 'patient-1';
  }

  @override
  Future<String?> findSos({
    required String patientId,
    required String idempotencyKey,
  }) async {
    await hangLookup?.future;
    _checkOnline();
    return alerts[idempotencyKey];
  }

  @override
  Future<String> createSos({
    required String patientId,
    required String idempotencyKey,
    required DateTime occurredAt,
  }) async {
    await hangCreate?.future;
    _checkOnline();
    createCalls++;
    times.add(occurredAt);
    patientIds.add(patientId);
    final id = alerts.putIfAbsent(
      idempotencyKey,
      () => 'alert-${alerts.length + 1}',
    );
    if (loseReply) throw StateError('Connection lost before the reply');
    return id;
  }

  @override
  Stream<void> watchCareChanges(String patientId) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Not available in this test');
}

Future<String?> _saved(String userId) async =>
    (await SharedPreferences.getInstance()).getString(
      SosOutbox.storageKey(userId),
    );

Future<void> _seconds(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<(ProviderContainer, GoRouter)> _openApp(
  WidgetTester tester,
  _FakeServer server, {
  String path = '/patient/sos',
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final container = ProviderContainer(
    overrides: [careRepositoryProvider.overrideWithValue(server)],
  );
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
  return (container, router);
}

/// Stops the app's timers before the test ends.
Future<void> _closeApp(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  late _FakeServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _FakeServer();
  });

  group('saving and sending', () {
    testWidgets('an SOS is saved before it is sent, then removed', (
      tester,
    ) async {
      server.hangCreate = Completer<void>();
      final outbox = SosOutbox(repository: server, userId: 'ann');
      final result = outbox.trigger(patientId: 'patient-1');
      await tester.pump();

      expect(server.createCalls, 0);
      expect(await _saved('ann'), isNotNull);
      expect(outbox.state.sending, isTrue);
      // A request on its way cannot be stopped.
      expect(await outbox.cancel(), isFalse);

      server.hangCreate!.complete();
      expect(await result, isTrue);
      await tester.pump();
      expect(outbox.state.lastSent!.alertId, 'alert-1');
      expect(await _saved('ann'), isNull);
      outbox.dispose();
    });

    testWidgets('a failed SOS is retried with its original time', (
      tester,
    ) async {
      server.offline = true;
      final pressedAt = DateTime(2026, 12, 1, 9);
      final outbox = SosOutbox(
        repository: server,
        userId: 'ann',
        now: () => pressedAt,
      );
      expect(await outbox.trigger(patientId: 'patient-1'), isFalse);
      expect(outbox.state.failed, isTrue);

      server.offline = false;
      await _seconds(tester, 6);

      expect(outbox.state.pending, isNull);
      expect(server.times.single, pressedAt);
      outbox.dispose();
    });

    testWidgets('an unsent SOS survives closing the app', (tester) async {
      server.offline = true;
      final first = SosOutbox(repository: server, userId: 'ann');
      // Opened offline, so the patient is not known yet.
      await first.trigger(patientId: '');
      final key = first.state.pending!.key;
      first.dispose();

      server.offline = false;
      final sent = <SentSos>[];
      final second = SosOutbox(
        repository: server,
        userId: 'ann',
        onSent: sent.add,
      );
      await tester.pump();
      await tester.pump();

      expect(server.alerts.keys.single, key);
      expect(server.patientIds.single, 'patient-1');
      expect(sent.single.patientId, 'patient-1');
      expect(await _saved('ann'), isNull);
      second.dispose();
    });

    testWidgets('returning to the app tries again right away', (tester) async {
      server.offline = true;
      final outbox = SosOutbox(repository: server, userId: 'ann');
      await outbox.trigger(patientId: 'patient-1');
      server.offline = false;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(outbox.state.lastSent, isNotNull);
      outbox.dispose();
    });

    testWidgets('a lost reply does not create the SOS again', (tester) async {
      server.loseReply = true;
      final outbox = SosOutbox(repository: server, userId: 'ann');
      expect(await outbox.trigger(patientId: 'patient-1'), isFalse);
      outbox.dispose();

      // Also after closing the app. Creating it again would undo a
      // caregiver's response.
      server.loseReply = false;
      final reopened = SosOutbox(repository: server, userId: 'ann');
      await tester.pump();
      await tester.pump();

      expect(reopened.state.lastSent!.alertId, 'alert-1');
      expect(server.createCalls, 1);
      reopened.dispose();
    });

    testWidgets('one account never sends another account\'s SOS', (
      tester,
    ) async {
      server.offline = true;
      final ann = SosOutbox(repository: server, userId: 'ann');
      await ann.trigger(patientId: 'patient-1');
      ann.dispose();
      server.offline = false;

      final ben = SosOutbox(repository: server, userId: 'ben');
      final caregiver = SosOutbox(
        repository: server,
        userId: 'ann',
        active: false,
      );
      await _seconds(tester, 70);

      expect(ben.state.pending, isNull);
      expect(caregiver.state.pending, isNull);
      expect(server.createCalls, 0);
      expect(await _saved('ann'), isNotNull);
      ben.dispose();
      caregiver.dispose();

      await SosOutbox.clearSaved('ann');
      expect(await _saved('ann'), isNull);
    });

    testWidgets('a cancelled SOS is not sent later', (tester) async {
      server.offline = true;
      final outbox = SosOutbox(repository: server, userId: 'ann');
      await outbox.trigger(patientId: 'patient-1');
      expect(await outbox.cancel(), isTrue);
      outbox.dispose();

      server.offline = false;
      final reopened = SosOutbox(repository: server, userId: 'ann');
      await _seconds(tester, 70);

      expect(server.createCalls, 0);
      reopened.dispose();
    });

    testWidgets('an attempt that timed out cannot send a cancelled SOS', (
      tester,
    ) async {
      server.offline = true;
      final outbox = SosOutbox(repository: server, userId: 'ann');
      await outbox.trigger(patientId: 'patient-1');

      // The retry hangs while checking the server, then times out.
      server
        ..offline = false
        ..hangLookup = Completer<void>();
      await _seconds(tester, 21);
      expect(outbox.state.sending, isFalse);
      expect(await outbox.cancel(), isTrue);

      server.hangLookup!.complete();
      await tester.pump();
      await tester.pump();
      expect(server.createCalls, 0);
      outbox.dispose();
    });

    testWidgets('asking again soon keeps one SOS, later makes a new one', (
      tester,
    ) async {
      server.offline = true;
      var now = DateTime(2026, 12, 1, 9);
      final outbox = SosOutbox(
        repository: server,
        userId: 'ann',
        now: () => now,
      );
      await outbox.trigger(patientId: 'patient-1');
      final key = outbox.state.pending!.key;

      now = now.add(const Duration(minutes: 1));
      await outbox.trigger(patientId: 'patient-1');
      expect(outbox.state.pending!.key, key);

      now = now.add(const Duration(hours: 1));
      server.offline = false;
      expect(await outbox.trigger(patientId: 'patient-1'), isTrue);
      expect(server.times.single, now);
      await tester.pump();
      expect(await _saved('ann'), isNull);
      outbox.dispose();
    });

    testWidgets('unreadable saved data does not block a new SOS', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        SosOutbox.storageKey('ann'): 'not valid',
      });
      final outbox = SosOutbox(repository: server, userId: 'ann');
      expect(await outbox.trigger(patientId: 'patient-1'), isTrue);
      outbox.dispose();
    });
  });

  group('screens', () {
    testWidgets('SOS works when Memora is opened offline', (tester) async {
      server.offline = true;
      final (container, router) = await _openApp(
        tester,
        server,
        path: '/patient/today',
      );
      expect(find.text('Unable to load data'), findsOneWidget);

      router.go('/patient/sos');
      await _seconds(tester, 1);
      expect(find.text('Unable to load data'), findsNothing);
      expect(find.text('Open Phone app'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.touch_app_rounded));
      await tester.pump();
      expect(find.text('CANCEL SOS'), findsOneWidget);

      // A failed refresh must not stop the countdown.
      await _seconds(tester, 2);
      container.invalidate(careBootstrapProvider);
      await _seconds(tester, 4);

      expect(find.text('SOS not sent yet'), findsOneWidget);
      expect(find.text('CANCEL SOS'), findsNothing);
      expect(find.text('SOS sent'), findsNothing);

      router.go('/patient/today');
      await _seconds(tester, 1);
      expect(find.text('SOS not sent yet. Tap for help.'), findsOneWidget);
      await tester.tap(find.text('SOS not sent yet. Tap for help.'));
      await _seconds(tester, 1);

      server.offline = false;
      await _seconds(tester, 61);
      expect(find.text('SOS sent'), findsOneWidget);
      expect(server.createCalls, 1);
      expect(container.read(alertsProvider).single.id, 'alert-1');
      await _closeApp(tester, container);
    });

    testWidgets('cancel is hidden once sending starts', (tester) async {
      server.hangCreate = Completer<void>();
      final (container, _) = await _openApp(tester, server);
      await tester.tap(find.byIcon(Icons.touch_app_rounded));
      await _seconds(tester, 6);

      expect(find.text('Sending SOS...'), findsOneWidget);
      expect(find.text('CANCEL SOS'), findsNothing);
      expect(find.text('Text my contacts'), findsOneWidget);

      server.hangCreate!.complete();
      await _seconds(tester, 1);
      expect(find.text('SOS sent'), findsOneWidget);
      await _closeApp(tester, container);
    });

    testWidgets('the patient can stop sending, after confirming', (
      tester,
    ) async {
      server.offline = true;
      final (container, _) = await _openApp(tester, server);
      await container
          .read(sosOutboxProvider.notifier)
          .trigger(patientId: 'patient-1');
      await tester.pump();

      await tester.ensureVisible(find.text('Stop sending'));
      await tester.pump();
      await tester.tap(find.text('Stop sending'));
      await _seconds(tester, 1);
      expect(find.text('Stop sending this SOS?'), findsOneWidget);
      await tester.tap(find.text('Stop sending').last);
      await _seconds(tester, 1);

      expect(container.read(sosOutboxProvider).pending, isNull);
      expect(find.byIcon(Icons.touch_app_rounded), findsOneWidget);
      await _closeApp(tester, container);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('the unsent SOS fits at ${scale}x text', (tester) async {
        server.offline = true;
        final (container, router) = await _openApp(
          tester,
          server,
          textScale: scale,
        );
        await container
            .read(sosOutboxProvider.notifier)
            .trigger(patientId: 'patient-1');
        await _seconds(tester, 1);
        expect(find.text('SOS not sent yet'), findsOneWidget);
        expect(tester.takeException(), isNull);

        router.go('/patient/settings');
        await _seconds(tester, 1);
        expect(find.text('SOS not sent yet. Tap for help.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _closeApp(tester, container);
      });
    }
  });
}
