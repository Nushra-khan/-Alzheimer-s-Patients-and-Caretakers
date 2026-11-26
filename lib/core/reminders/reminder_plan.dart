import '../models/models.dart';

/// One reminder to show on the patient's phone: every day at a time, every
/// week on one weekday at a time, or once at a moment (a follow-up for a
/// dose not yet taken).
class PlannedReminder {
  const PlannedReminder.daily({
    required this.id,
    required this.title,
    required this.body,
    required int this.hour,
    required int this.minute,
  }) : weekday = null,
       at = null;

  const PlannedReminder.weekly({
    required this.id,
    required this.title,
    required this.body,
    required int this.weekday,
    required int this.hour,
    required int this.minute,
  }) : at = null;

  const PlannedReminder.once({
    required this.id,
    required this.title,
    required this.body,
    required DateTime this.at,
  }) : weekday = null,
       hour = null,
       minute = null;

  final int id;
  final String title;
  final String body;

  /// ISO weekday (1 = Monday) for weekly reminders.
  final int? weekday;
  final int? hour;
  final int? minute;
  final DateTime? at;

  bool get repeatsDaily => at == null && weekday == null;
  bool get repeatsWeekly => weekday != null;

  /// Changes whenever anything about the reminder changes, so the phone is
  /// only rescheduled when needed.
  String get signature => '$id|$title|$body|$weekday|$hour|$minute|$at';
}

/// Follow-up reminder delay after a dose's time, matching the server's
/// 30-minute grace period before a dose counts as overdue.
const followUpDelay = Duration(minutes: 30);

/// Builds the reminders for the patient's phone: one daily reminder per
/// medicine and routine, plus a one-off "did you take it?" follow-up for
/// each of today's doses that is still pending.
List<PlannedReminder> planReminders({
  required List<MedicationModel> medications,
  required List<RoutineItem> routines,
  required List<DoseInstance> todayDoses,
  required DateTime now,
}) {
  final plan = <PlannedReminder>[];
  for (final medication in medications) {
    final details = [
      medication.dosage,
      medication.instructions,
    ].where((part) => part.trim().isNotEmpty).join(' • ');
    final title = 'Time for ${medication.name}';
    final body = details.isEmpty ? 'Open Memora to mark it as taken.' : details;
    if (medication.isEveryDay) {
      plan.add(
        PlannedReminder.daily(
          id: stableReminderId('medication:${medication.id}'),
          title: title,
          body: body,
          hour: medication.hour,
          minute: medication.minute,
        ),
      );
    } else {
      for (final weekday in medication.weekdays.toSet()) {
        plan.add(
          PlannedReminder.weekly(
            id: stableReminderId('medication:${medication.id}:$weekday'),
            title: title,
            body: body,
            weekday: weekday,
            hour: medication.hour,
            minute: medication.minute,
          ),
        );
      }
    }
  }
  for (final routine in routines) {
    final time = parseClockTime(routine.time);
    if (time == null) continue;
    plan.add(
      PlannedReminder.daily(
        id: stableReminderId('routine:${routine.id}'),
        title: routine.title,
        body: routine.subtitle.trim().isEmpty
            ? "It's time for your routine."
            : routine.subtitle,
        hour: time.hour,
        minute: time.minute,
      ),
    );
  }
  for (final dose in todayDoses) {
    if (!dose.isPending) continue;
    final followUp = dose.scheduledFor.add(followUpDelay);
    if (!followUp.isAfter(now)) continue;
    plan.add(
      PlannedReminder.once(
        id: stableReminderId('follow-up:${dose.id}'),
        title: 'Did you take ${dose.medicineName}?',
        body: 'Open Memora and tap Mark as taken.',
        at: followUp,
      ),
    );
  }
  return plan;
}

/// A notification ID that stays the same for the same key across app
/// restarts (String.hashCode is not guaranteed to). FNV-1a, 31 bits.
int stableReminderId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// Reads times like "8:00 AM" or "08:30 pm". Returns null when invalid.
({int hour, int minute})? parseClockTime(String value) {
  final match = RegExp(
    r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
    caseSensitive: false,
  ).firstMatch(value.trim());
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour < 1 || hour > 12 || minute > 59) return null;
  if (hour == 12) hour = 0;
  if (match.group(3)!.toUpperCase() == 'PM') hour += 12;
  return (hour: hour, minute: minute);
}
