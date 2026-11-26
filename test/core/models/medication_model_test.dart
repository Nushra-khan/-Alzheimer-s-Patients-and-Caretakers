import 'package:alzheimers_care/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

MedicationModel _medication({List<int> weekdays = const [], DateTime? endsOn}) {
  return MedicationModel(
    id: 'med-1',
    name: 'Donepezil',
    dosage: '10mg',
    instructions: '',
    hour: 9,
    minute: 0,
    startsOn: DateTime(2026, 11, 23),
    weekdays: weekdays,
    endsOn: endsOn,
  );
}

void main() {
  // 23 Nov 2026 is a Monday.
  final monday = DateTime(2026, 11, 23);
  final tuesday = DateTime(2026, 11, 24);

  test('a daily medicine runs every day from its start date', () {
    final medication = _medication();
    expect(medication.isEveryDay, isTrue);
    expect(medication.runsOn(monday), isTrue);
    expect(medication.runsOn(tuesday), isTrue);
    expect(medication.runsOn(DateTime(2026, 11, 22)), isFalse);
  });

  test('a weekday medicine only runs on its chosen days', () {
    final medication = _medication(weekdays: const [1, 3, 5]);
    expect(medication.isEveryDay, isFalse);
    expect(medication.runsOn(monday), isTrue);
    expect(medication.runsOn(tuesday), isFalse);
  });

  test('a medicine stops after its end date', () {
    final medication = _medication(endsOn: tuesday);
    expect(medication.runsOn(tuesday.add(const Duration(hours: 20))), isTrue);
    expect(medication.runsOn(DateTime(2026, 11, 25)), isFalse);
  });

  test('copyWith can clear the end date', () {
    final medication = _medication(endsOn: tuesday);
    expect(medication.copyWith(clearEndsOn: true).endsOn, isNull);
    expect(medication.copyWith(weekdays: const [6, 7]).endsOn, tuesday);
  });
}
