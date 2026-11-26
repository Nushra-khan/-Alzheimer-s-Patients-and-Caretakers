import 'package:alzheimers_care/core/models/models.dart';
import 'package:alzheimers_care/core/reminders/reminder_plan.dart';
import 'package:flutter_test/flutter_test.dart';

MedicationModel _medication({String id = 'med-1', int hour = 9}) =>
    MedicationModel(
      id: id,
      name: 'Donepezil',
      dosage: '10 mg',
      instructions: 'After food',
      hour: hour,
      minute: 30,
      startsOn: DateTime(2026, 11, 1),
    );

DoseInstance _dose(DateTime at, DoseStatus status) => DoseInstance(
  id: 'dose-1',
  medicationId: 'med-1',
  medicineName: 'Donepezil',
  dosage: '10 mg',
  instructions: '',
  scheduledFor: at,
  status: status,
);

void main() {
  final now = DateTime(2026, 11, 26, 10, 0);

  test('each medicine gets a daily reminder at its time', () {
    final plan = planReminders(
      medications: [_medication()],
      routines: const [],
      todayDoses: const [],
      now: now,
    );
    expect(plan, hasLength(1));
    expect(plan.single.repeatsDaily, isTrue);
    expect((plan.single.hour, plan.single.minute), (9, 30));
    expect(plan.single.title, 'Time for Donepezil');
    expect(plan.single.body, '10 mg • After food');
  });

  test('a weekday medicine gets one weekly reminder per chosen day', () {
    final plan = planReminders(
      medications: [
        MedicationModel(
          id: 'med-2',
          name: 'Vitamin D',
          dosage: '1 capsule',
          instructions: '',
          hour: 8,
          minute: 0,
          startsOn: DateTime(2026, 11, 1),
          weekdays: const [1, 3, 5],
        ),
      ],
      routines: const [],
      todayDoses: const [],
      now: now,
    );
    expect(plan, hasLength(3));
    expect(plan.every((reminder) => reminder.repeatsWeekly), isTrue);
    expect(plan.map((reminder) => reminder.weekday), containsAll([1, 3, 5]));
    expect(plan.map((reminder) => reminder.id).toSet(), hasLength(3));
  });

  test('routines with a readable time get a daily reminder', () {
    final plan = planReminders(
      medications: const [],
      routines: [
        RoutineItem(
          id: 'r-1',
          title: 'Evening walk',
          subtitle: '',
          time: '06:15 PM',
          isCompleted: false,
        ),
        RoutineItem(
          id: 'r-2',
          title: 'Broken time',
          subtitle: '',
          time: 'later',
          isCompleted: false,
        ),
      ],
      todayDoses: const [],
      now: now,
    );
    expect(plan, hasLength(1));
    expect((plan.single.hour, plan.single.minute), (18, 15));
  });

  test('a pending dose gets one follow-up 30 minutes after its time', () {
    final plan = planReminders(
      medications: const [],
      routines: const [],
      todayDoses: [_dose(DateTime(2026, 11, 26, 9, 45), DoseStatus.scheduled)],
      now: now,
    );
    expect(plan, hasLength(1));
    expect(plan.single.repeatsDaily, isFalse);
    expect(plan.single.at, DateTime(2026, 11, 26, 10, 15));
  });

  test('no follow-up once taken or after the follow-up time', () {
    for (final dose in [
      _dose(DateTime(2026, 11, 26, 9, 45), DoseStatus.reportedTaken),
      _dose(DateTime(2026, 11, 26, 8, 0), DoseStatus.scheduled),
    ]) {
      final plan = planReminders(
        medications: const [],
        routines: const [],
        todayDoses: [dose],
        now: now,
      );
      expect(plan, isEmpty);
    }
  });

  test('reminder IDs are stable and differ between items', () {
    expect(stableReminderId('medication:a'), stableReminderId('medication:a'));
    expect(
      stableReminderId('medication:a'),
      isNot(stableReminderId('medication:b')),
    );
    expect(stableReminderId('medication:a'), greaterThanOrEqualTo(0));
  });

  test('clock times are parsed in 12-hour format', () {
    expect(parseClockTime('12:00 AM'), (hour: 0, minute: 0));
    expect(parseClockTime('12:05 pm'), (hour: 12, minute: 5));
    expect(parseClockTime('7:30 PM'), (hour: 19, minute: 30));
    expect(parseClockTime('13:00 PM'), isNull);
  });
}
