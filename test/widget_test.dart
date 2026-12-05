import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:alzheimers_care/main.dart';
import 'package:alzheimers_care/features/auth/reset_password_screen.dart';
import 'package:alzheimers_care/features/patient/settings/patient_settings_screen.dart';
import 'package:alzheimers_care/features/caregiver/schedules/schedules_screen.dart';
import 'package:alzheimers_care/features/caregiver/profile/caregiver_profile_screen.dart';
import 'package:alzheimers_care/features/patient/today/today_screen.dart';
import 'package:alzheimers_care/features/caregiver/dashboard/caregiver_dashboard_screen.dart';
import 'package:alzheimers_care/features/caregiver/location/location_screen.dart';
import 'package:alzheimers_care/features/caregiver/alerts/alerts_screen.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';

void main() {
  testWidgets('App opens directly to Login screen smoke test', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: MemoraApp()));

    expect(find.text('Memora'), findsOneWidget);
    expect(find.text('Sign in to continue'), findsNothing);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text("Don't have an account?"), findsOneWidget);
    expect(find.textContaining('Preview'), findsNothing);
    expect(find.text('Secure caregiver support'), findsNothing);

    await tester.ensureVisible(find.text('Sign up'));
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();

    expect(find.text('Sign up'), findsWidgets);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Confirm password'), findsOneWidget);
  });

  testWidgets('Login validates required credentials', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: MemoraApp()));

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Login'));
    await tester.tap(find.widgetWithText(FilledButton, 'Login'));
    await tester.pump();

    expect(find.text('Enter your email address'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  testWidgets('Forgot-password screen validates email', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: MemoraApp()));

    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    expect(find.text('Forgot your password?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send reset link'));
    await tester.pump();

    expect(find.text('Enter your email address'), findsOneWidget);
  });

  testWidgets('Reset-password screen validates both passwords', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ResetPasswordScreen())),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Update password'));
    await tester.pump();

    expect(find.text('Use at least 8 characters'), findsOneWidget);
  });

  testWidgets('Sign-up validates required account details', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: MemoraApp()));

    await tester.ensureVisible(find.text('Sign up'));
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign up'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign up'));
    await tester.pump();

    expect(find.text('Enter your full name'), findsOneWidget);
    expect(find.text('Enter your email address'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
  });

  testWidgets('patient must confirm before removing a caregiver', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: PatientSettingsScreen())),
    );

    final removeButton = find.byTooltip('Remove Sunita Sharma');
    await tester.scrollUntilVisible(
      removeButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(removeButton);
    await tester.pump();
    await tester.tap(removeButton);
    await tester.pumpAndSettle();

    expect(find.text('Remove caregiver?'), findsOneWidget);
    expect(find.text('Remove access'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Remove caregiver?'), findsNothing);
  });

  testWidgets('caregiver must confirm before stopping medication', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SchedulesScreen())),
    );

    final options = find.byTooltip('Medication options for Donepezil');
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop medication').last);
    await tester.pumpAndSettle();

    expect(find.text('Stop this medication?'), findsOneWidget);
    expect(
      find.textContaining('Past dose records will be kept.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Stop this medication?'), findsNothing);
  });

  testWidgets('caregiver can open prefilled medication editor', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SchedulesScreen())),
    );

    final options = find.byTooltip('Medication options for Donepezil');
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pumpAndSettle();

    expect(find.text('Edit medication'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Donepezil'), findsOneWidget);
    expect(find.widgetWithText(TextField, '10 mg • 1 Tablet'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Edit medication'), findsNothing);
  });

  testWidgets('caregiver can open the add-routine form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SchedulesScreen())),
    );

    final addRoutine = find.widgetWithText(OutlinedButton, 'Add');
    await tester.ensureVisible(addRoutine);
    await tester.tap(addRoutine);
    await tester.pumpAndSettle();

    expect(find.text('Add routine'), findsWidgets);
    expect(find.text('Routine title'), findsOneWidget);
    expect(find.text('Reminder time'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('caregiver must confirm before stopping a routine', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SchedulesScreen())),
    );

    final options = find.byTooltip('Routine options for Morning Garden Walk');
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop routine'));
    await tester.pumpAndSettle();

    expect(find.text('Stop this routine?'), findsOneWidget);
    expect(
      find.textContaining('Past completion records will be kept.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Stop this routine?'), findsNothing);
  });

  testWidgets('caregiver can open the add emergency contact form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: CaregiverProfileScreen())),
    );

    final addContact = find.widgetWithText(OutlinedButton, 'Add');
    await tester.ensureVisible(addContact);
    await tester.tap(addContact);
    await tester.pumpAndSettle();

    expect(find.text('Add emergency contact'), findsOneWidget);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Priority'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('caregiver must confirm before removing emergency contact', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: CaregiverProfileScreen())),
    );

    final options = find.byTooltip(
      'Contact options for Sunita Sharma (Spouse)',
    );
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove contact'));
    await tester.pumpAndSettle();

    expect(find.text('Remove emergency contact?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Remove emergency contact?'), findsNothing);
  });

  testWidgets('patient must confirm before skipping a dose', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: TodayScreen())),
    );

    final skip = find.widgetWithText(OutlinedButton, 'Skip').first;
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(find.text('Skip this dose?'), findsOneWidget);

    await tester.tap(find.text('Skip dose'));
    await tester.pumpAndSettle();
    expect(find.text('Skipped today'), findsOneWidget);
    expect(find.text('Undo'), findsWidgets);
  });

  testWidgets('patient pull-to-refresh reloads care data', (
    WidgetTester tester,
  ) async {
    var refreshCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          careBootstrapProvider.overrideWith((ref) async {
            refreshCount++;
            return CareBootstrapStatus.ready;
          }),
        ],
        child: const MaterialApp(home: TodayScreen()),
      ),
    );

    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await indicator.onRefresh();
    await tester.pump();

    expect(refreshCount, 1);
  });

  testWidgets('caregiver pull-to-refresh reloads care data', (
    WidgetTester tester,
  ) async {
    var refreshCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          careBootstrapProvider.overrideWith((ref) async {
            refreshCount++;
            return CareBootstrapStatus.ready;
          }),
        ],
        child: const MaterialApp(home: CaregiverDashboardScreen()),
      ),
    );

    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await indicator.onRefresh();
    await tester.pump();

    expect(refreshCount, 1);
  });

  testWidgets('offline device state is shown instead of connected status', (
    WidgetTester tester,
  ) async {
    final offlinePatient = _offlinePatient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientProvider.overrideWith(
            (ref) =>
                PatientNotifier(useDemoData: false)..replace(offlinePatient),
          ),
        ],
        child: const MaterialApp(home: PatientSettingsScreen()),
      ),
    );

    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
  });

  testWidgets('location view marks offline data as stale', (
    WidgetTester tester,
  ) async {
    final offlinePatient = _offlinePatient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientProvider.overrideWith(
            (ref) =>
                PatientNotifier(useDemoData: false)..replace(offlinePatient),
          ),
        ],
        child: const MaterialApp(home: LocationScreen()),
      ),
    );

    expect(find.textContaining('Device offline • updated'), findsOneWidget);
    expect(find.text('DEVICE OFFLINE'), findsOneWidget);
    expect(find.text('Updated 3 min ago'), findsNothing);
    expect(find.text('SAFE ZONE'), findsNothing);
  });

  testWidgets('missing device telemetry is shown as unavailable', (
    WidgetTester tester,
  ) async {
    final neverSyncedPatient = _neverSyncedPatient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientProvider.overrideWith(
            (ref) =>
                PatientNotifier(useDemoData: false)
                  ..replace(neverSyncedPatient),
          ),
        ],
        child: const MaterialApp(home: PatientSettingsScreen()),
      ),
    );

    expect(find.text('Battery unavailable'), findsOneWidget);
    expect(find.text('0% Battery'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientProvider.overrideWith(
            (ref) =>
                PatientNotifier(useDemoData: false)
                  ..replace(neverSyncedPatient),
          ),
        ],
        child: const MaterialApp(home: LocationScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Device has not synced'), findsOneWidget);
    expect(find.textContaining('just now'), findsNothing);
  });

  testWidgets('caregiver dashboard does not mark offline location as safe', (
    WidgetTester tester,
  ) async {
    final offlinePatient = _offlinePatient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          patientProvider.overrideWith(
            (ref) =>
                PatientNotifier(useDemoData: false)..replace(offlinePatient),
          ),
        ],
        child: const MaterialApp(home: CaregiverDashboardScreen()),
      ),
    );

    expect(find.text('Phone is offline'), findsOneWidget);
    expect(find.text('Inside the safe zone'), findsNothing);
  });

  testWidgets('tapping a selected alert filter returns to all alerts', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: AlertsScreen())),
    );
    final activeChipFinder = find.byWidgetPredicate(
      (widget) =>
          widget is FilterChip &&
          widget.label is Text &&
          ((widget.label as Text).data ?? '').startsWith('Active'),
    );
    final allChipFinder = find.byWidgetPredicate(
      (widget) =>
          widget is FilterChip &&
          widget.label is Text &&
          ((widget.label as Text).data ?? '').startsWith('All'),
    );

    await tester.tap(activeChipFinder);
    await tester.pump();
    expect(tester.widget<FilterChip>(activeChipFinder).selected, isTrue);

    await tester.tap(activeChipFinder);
    await tester.pump();
    expect(tester.widget<FilterChip>(activeChipFinder).selected, isFalse);
    expect(tester.widget<FilterChip>(allChipFinder).selected, isTrue);
  });

  testWidgets('location view blocks edits when no safe zone exists', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          safeZoneProvider.overrideWith(
            (ref) => SafeZoneNotifier(useDemoData: false),
          ),
        ],
        child: const MaterialApp(home: LocationScreen()),
      ),
    );

    expect(find.text('Safe zone not configured'), findsOneWidget);
    final safeZoneButton = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton &&
          widget.icon is Icon &&
          (widget.icon as Icon).icon == Icons.tune_rounded,
    );
    expect(tester.widget<IconButton>(safeZoneButton).onPressed, isNull);
  });

  testWidgets('location view identifies who configured Home', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LocationScreen())),
    );

    expect(find.textContaining('Set by Demo caregiver on'), findsOneWidget);
  });
}

PatientModel _offlinePatient() => PatientModel(
  id: 'offline-patient',
  name: 'Offline Patient',
  dateOfBirth: DateTime(1950),
  photoUrl: '',
  batteryLevel: 15,
  isDeviceOnline: false,
  locationSharingEnabled: true,
  lastSyncTime: DateTime.now().subtract(const Duration(minutes: 30)),
  safeZoneStatus: SafeZoneStatus.unknown,
  lastKnownLocationName: 'Last known location',
);

PatientModel _neverSyncedPatient() => PatientModel(
  id: 'new-patient',
  name: 'New Patient',
  dateOfBirth: DateTime(1950),
  photoUrl: '',
  batteryLevel: null,
  isDeviceOnline: false,
  locationSharingEnabled: false,
  lastSyncTime: null,
  safeZoneStatus: SafeZoneStatus.unknown,
  lastKnownLocationName: 'Location unavailable',
);
