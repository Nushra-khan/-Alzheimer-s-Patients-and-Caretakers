import 'package:alzheimers_care/app/theme.dart';
import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/providers/app_state.dart';
import 'package:alzheimers_care/features/caregiver/dashboard/caregiver_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _openHome(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 1600);
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const CaregiverDashboardScreen(),
      ),
    ),
  );
  return container;
}

AlertModel _alert(
  String title, {
  AlertType type = AlertType.overdueDose,
  AlertSeverity severity = AlertSeverity.warning,
  int minutesAgo = 5,
}) => AlertModel(
  id: title,
  patientId: 'p-1',
  patientName: 'Ramesh Sharma',
  type: type,
  severity: severity,
  title: title,
  description: 'Details for $title',
  timestamp: DateTime.now().subtract(Duration(minutes: minutesAgo)),
  status: AlertStatus.active,
);

DoseInstance _dose(String name, DoseStatus status, Duration fromNow) =>
    DoseInstance(
      id: name,
      medicationId: name,
      medicineName: name,
      dosage: '1 tablet',
      instructions: '',
      scheduledFor: DateTime.now().add(fromNow),
      status: status,
    );

PatientModel _patient({
  required bool online,
  required Duration lastSync,
  int? battery = 84,
}) => PatientModel(
  id: 'p-1',
  name: 'Ramesh Sharma',
  dateOfBirth: DateTime(1954, 1, 15),
  photoUrl: '',
  batteryLevel: battery,
  isDeviceOnline: online,
  locationSharingEnabled: true,
  lastSyncTime: DateTime.now().subtract(lastSync),
  safeZoneStatus: online ? SafeZoneStatus.inside : SafeZoneStatus.offline,
  lastKnownLocationName: 'Last location at 2:00 PM',
);

void main() {
  testWidgets('every critical alert shows in full, with SOS first', (
    tester,
  ) async {
    final container = await _openHome(tester);
    container.read(alertsProvider.notifier).replace([
      _alert('Low battery', type: AlertType.lowBattery, minutesAgo: 1),
      _alert(
        'Left safe zone',
        type: AlertType.safeZoneExit,
        severity: AlertSeverity.critical,
        minutesAgo: 2,
      ),
      _alert(
        'SOS',
        type: AlertType.sos,
        severity: AlertSeverity.critical,
        minutesAgo: 30,
      ),
    ]);
    await tester.pump();

    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Left safe zone'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('SOS')).dy,
      lessThan(tester.getTopLeft(find.text('Left safe zone')).dy),
    );
    expect(find.text('Acknowledge'), findsNWidgets(2));
    expect(find.text('Low battery'), findsNothing);
    expect(find.text('See 1 more alert'), findsOneWidget);
  });

  testWidgets('without critical alerts only the newest one shows', (
    tester,
  ) async {
    final container = await _openHome(tester);
    container.read(alertsProvider.notifier).replace([
      _alert('Older', minutesAgo: 50),
      _alert('Newest', minutesAgo: 1),
      _alert('Middle', minutesAgo: 20),
    ]);
    await tester.pump();

    expect(find.text('Newest'), findsOneWidget);
    expect(find.text('Older'), findsNothing);
    expect(find.text('See 2 more alerts'), findsOneWidget);

    await tester.tap(find.text('Acknowledge'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Newest'), findsNothing);
    expect(find.text('Middle'), findsOneWidget);
    expect(find.text('Alert acknowledged'), findsOneWidget);
  });

  testWidgets('skipped doses are not counted as taken', (tester) async {
    final container = await _openHome(tester);
    container.read(doseInstancesProvider.notifier).replace([
      _dose('Done', DoseStatus.reportedTaken, const Duration(hours: -5)),
      _dose('Missed on purpose', DoseStatus.skipped, const Duration(hours: -4)),
      _dose('Later', DoseStatus.scheduled, const Duration(hours: 2)),
    ]);
    await tester.pump();

    expect(find.text('1 of 3 taken, 1 skipped'), findsOneWidget);
  });

  testWidgets('shows every late dose and all the next ones due', (
    tester,
  ) async {
    final container = await _openHome(tester);
    final next = _dose(
      'Next A',
      DoseStatus.scheduled,
      const Duration(hours: 1),
    );
    container.read(doseInstancesProvider.notifier).replace([
      _dose('Taken', DoseStatus.reportedTaken, const Duration(hours: -6)),
      _dose('Overdue A', DoseStatus.overdue, const Duration(hours: -5)),
      _dose('Overdue B', DoseStatus.overdue, const Duration(hours: -4)),
      _dose('Just due', DoseStatus.scheduled, const Duration(minutes: -5)),
      next,
      DoseInstance(
        id: 'Next B',
        medicationId: 'Next B',
        medicineName: 'Next B',
        dosage: '1 tablet',
        instructions: '',
        scheduledFor: next.scheduledFor,
        status: DoseStatus.scheduled,
      ),
      _dose('Much later', DoseStatus.scheduled, const Duration(hours: 3)),
    ]);
    await tester.pump();

    for (final name in [
      'Overdue A',
      'Overdue B',
      'Just due',
      'Next A',
      'Next B',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Taken'), findsNothing);
    expect(find.text('Much later'), findsNothing);
    expect(find.textContaining('Overdue since'), findsNWidgets(2));
    expect(find.textContaining('Was due at'), findsOneWidget);
  });

  testWidgets('an offline phone never looks safe or current', (tester) async {
    final container = await _openHome(tester);
    expect(find.text('Inside the safe zone'), findsOneWidget);
    expect(find.text('Battery 84%'), findsOneWidget);

    container
        .read(patientProvider.notifier)
        .replace(_patient(online: false, lastSync: const Duration(hours: 2)));
    await tester.pump();

    expect(find.text('Phone is offline'), findsOneWidget);
    expect(find.text('Inside the safe zone'), findsNothing);
    expect(find.text('Battery was 84%'), findsOneWidget);
    expect(find.text('Updated 2 hr ago'), findsOneWidget);
  });
}
