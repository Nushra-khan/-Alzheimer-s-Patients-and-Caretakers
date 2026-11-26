import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/app_state.dart';
import '../../auth/auth_service.dart';

enum _MedicationAction { edit, deactivate }

enum _RoutineAction { edit, deactivate }

class SchedulesScreen extends ConsumerWidget {
  const SchedulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medications = ref.watch(medicationsProvider);
    final todayDoses = ref.watch(doseInstancesProvider);
    final routines = ref.watch(routinesProvider);

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MedicationsHeader(
                medicationCount: medications.length,
                todayDoses: todayDoses,
                onAdd: () => _showAddMedicationDialog(context, ref),
              ),
              const _WeekHistory(),
              const SizedBox(height: 18),
              if (medications.isEmpty)
                _EmptyMedications(
                  onAdd: () => _showAddMedicationDialog(context, ref),
                )
              else
                for (final med in medications)
                  _MedicationTile(
                    medication: med,
                    badge: _medicationBadge(med, todayDoses),
                    time: _formatTime(context, med.hour, med.minute),
                    schedule: _scheduleLabel(context, med),
                    onEdit: () => _showEditMedicationDialog(context, ref, med),
                    onStop: () =>
                        _confirmMedicationDeactivation(context, ref, med),
                  ),
              const SizedBox(height: 28),

              // Daily Routine Reminders Management
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Routine',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showRoutineDialog(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              ...routines.map(
                (routine) => Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 1,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: Icon(
                      routine.isCompleted
                          ? Icons.task_alt_rounded
                          : Icons.schedule_rounded,
                      color: routine.isCompleted
                          ? AppTheme.successGreen
                          : AppTheme.primaryColor,
                      size: 26,
                    ),
                    title: Text(
                      routine.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    subtitle: Text('${routine.subtitle} • ${routine.time}'),
                    trailing: PopupMenuButton<_RoutineAction>(
                      tooltip: 'Routine options for ${routine.title}',
                      onSelected: (action) {
                        switch (action) {
                          case _RoutineAction.edit:
                            _showRoutineDialog(context, ref, routine: routine);
                            break;
                          case _RoutineAction.deactivate:
                            _confirmRoutineDeactivation(context, ref, routine);
                            break;
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: _RoutineAction.edit,
                          child: Row(
                            children: [
                              Icon(
                                Icons.edit_outlined,
                                color: AppTheme.primaryColor,
                              ),
                              SizedBox(width: 10),
                              Text('Edit routine'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: _RoutineAction.deactivate,
                          child: Row(
                            children: [
                              Icon(
                                Icons.remove_circle_outline_rounded,
                                color: AppTheme.alertRed,
                              ),
                              SizedBox(width: 10),
                              Text('Stop routine'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRoutineDialog(
    BuildContext context,
    WidgetRef ref, {
    RoutineItem? routine,
  }) async {
    final titleController = TextEditingController(text: routine?.title ?? '');
    final descriptionController = TextEditingController(
      text: routine?.subtitle ?? '',
    );
    final existingTime = routine == null
        ? null
        : _parseScheduledTime(routine.time);
    var routineTime = existingTime == null
        ? const TimeOfDay(hour: 8, minute: 0)
        : TimeOfDay.fromDateTime(existingTime);
    var isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(routine == null ? 'Add routine' : 'Edit routine'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  enabled: !isSaving,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Routine title',
                    hintText: 'Morning walk',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  enabled: !isSaving,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: '15-minute gentle walk',
                  ),
                ),
                const SizedBox(height: 12),
                _TimeField(
                  label: 'Reminder time',
                  time: routineTime,
                  enabled: !isSaving,
                  onChanged: (value) =>
                      setDialogState(() => routineTime = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final title = titleController.text.trim();
                      final scheduledFor = _nextOccurrence(routineTime);
                      if (title.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Routine title is required.'),
                          ),
                        );
                        return;
                      }
                      setDialogState(() => isSaving = true);
                      final displayTime = TimeOfDay.fromDateTime(
                        scheduledFor,
                      ).format(context);
                      try {
                        final notifier = ref.read(routinesProvider.notifier);
                        if (routine == null) {
                          final timestamp =
                              DateTime.now().microsecondsSinceEpoch;
                          await notifier.addRoutine(
                            RoutineItem(
                              id: 'routine-$timestamp',
                              title: title,
                              subtitle: descriptionController.text.trim(),
                              time: displayTime,
                              isCompleted: false,
                            ),
                            patientId: ref.read(patientProvider).id,
                            scheduledFor: scheduledFor,
                          );
                        } else {
                          await notifier.updateRoutine(
                            routineId: routine.id,
                            title: title,
                            description: descriptionController.text,
                            displayTime: displayTime,
                            scheduledFor: scheduledFor,
                          );
                        }
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              routine == null
                                  ? '$title added.'
                                  : '$title updated.',
                            ),
                          ),
                        );
                      } catch (_) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSaving = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              routine == null
                                  ? 'Unable to add routine. Please try again.'
                                  : 'Unable to update routine. Please try again.',
                            ),
                          ),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Text(routine == null ? 'Add routine' : 'Save changes'),
            ),
          ],
        ),
      ),
    );

    titleController.dispose();
    descriptionController.dispose();
  }

  Future<void> _confirmRoutineDeactivation(
    BuildContext context,
    WidgetRef ref,
    RoutineItem routine,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop this routine?'),
        content: Text(
          '${routine.title} will be removed from the active schedule. Past completion records will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.alertRed),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Stop routine'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(routinesProvider.notifier).deactivateRoutine(routine.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${routine.title} is no longer active.')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to stop routine. Please try again.'),
        ),
      );
    }
  }

  Future<void> _showEditMedicationDialog(
    BuildContext context,
    WidgetRef ref,
    MedicationModel medication,
  ) async {
    final nameController = TextEditingController(text: medication.name);
    final dosageController = TextEditingController(text: medication.dosage);
    final instructionsController = TextEditingController(
      text: medication.instructions,
    );
    var time = TimeOfDay(hour: medication.hour, minute: medication.minute);
    var weekdays = {...medication.weekdays};
    var endsOn = medication.endsOn;
    var isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Edit medication'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  enabled: !isSaving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Medicine'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: dosageController,
                  enabled: !isSaving,
                  decoration: const InputDecoration(labelText: 'Dosage'),
                ),
                const SizedBox(height: 12),
                _TimeField(
                  label: 'Time',
                  time: time,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => time = value),
                ),
                const SizedBox(height: 16),
                _DaysField(
                  weekdays: weekdays,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => weekdays = value),
                ),
                const SizedBox(height: 12),
                _EndDateField(
                  endsOn: endsOn,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => endsOn = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: instructionsController,
                  enabled: !isSaving,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Instructions'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameController.text.trim();
                      final dosage = dosageController.text.trim();
                      final instructions = instructionsController.text.trim();
                      if (name.isEmpty || dosage.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Medicine and dosage are required.'),
                          ),
                        );
                        return;
                      }
                      final patientId = ref.read(patientProvider).id;
                      final detailsChanged =
                          name != medication.name ||
                          dosage != medication.dosage ||
                          instructions != medication.instructions;
                      final timeChanged =
                          time.hour != medication.hour ||
                          time.minute != medication.minute;
                      final daysChanged =
                          !_sameDays(weekdays, medication.weekdays) ||
                          endsOn != medication.endsOn;
                      setDialogState(() => isSaving = true);
                      try {
                        if (detailsChanged) {
                          await ref
                              .read(doseInstancesProvider.notifier)
                              .updateMedicationDetails(
                                patientId: patientId,
                                medicationId: medication.id,
                                medicineName: name,
                                dosage: dosage,
                                instructions: instructions,
                              );
                          ref
                              .read(medicationsProvider.notifier)
                              .updateDetails(
                                medicationId: medication.id,
                                name: name,
                                dosage: dosage,
                                instructions: instructions,
                              );
                        }
                        if (timeChanged) {
                          await ref
                              .read(medicationsProvider.notifier)
                              .updateTime(
                                patientId: patientId,
                                medicationId: medication.id,
                                hour: time.hour,
                                minute: time.minute,
                              );
                          ref
                              .read(doseInstancesProvider.notifier)
                              .moveTodayDose(
                                medication.id,
                                time.hour,
                                time.minute,
                              );
                        }
                        if (daysChanged) {
                          await ref
                              .read(medicationsProvider.notifier)
                              .updateDays(
                                patientId: patientId,
                                medicationId: medication.id,
                                weekdays: weekdays.toList(),
                                endsOn: endsOn,
                              );
                          // Today's dose may have been added or removed.
                          await refreshCareData(ref);
                        }
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('$name updated.')),
                        );
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSaving = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(readableAuthError(error))),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save changes'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    dosageController.dispose();
    instructionsController.dispose();
  }

  Future<void> _confirmMedicationDeactivation(
    BuildContext context,
    WidgetRef ref,
    MedicationModel medication,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop this medication?'),
        content: Text(
          '${medication.name} will be removed from the active schedule. '
          'Past dose records will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.alertRed),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Stop medication'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(doseInstancesProvider.notifier)
          .deactivateMedication(
            patientId: ref.read(patientProvider).id,
            medicationId: medication.id,
          );
      ref.read(medicationsProvider.notifier).remove(medication.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${medication.name} is no longer active.')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(readableAuthError(error))),
      );
    }
  }

  Future<void> _showAddMedicationDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameCtrl = TextEditingController();
    final dosageCtrl = TextEditingController();
    final instCtrl = TextEditingController();
    var time = const TimeOfDay(hour: 9, minute: 0);
    var weekdays = <int>{};
    DateTime? endsOn;
    var isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Add medication'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  enabled: !isSaving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Medicine',
                    hintText: 'Donepezil',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: dosageCtrl,
                  enabled: !isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Dosage',
                    hintText: '10mg - 1 tablet',
                  ),
                ),
                const SizedBox(height: 12),
                _TimeField(
                  label: 'Time',
                  time: time,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => time = value),
                ),
                const SizedBox(height: 16),
                _DaysField(
                  weekdays: weekdays,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => weekdays = value),
                ),
                const SizedBox(height: 12),
                _EndDateField(
                  endsOn: endsOn,
                  enabled: !isSaving,
                  onChanged: (value) => setDialogState(() => endsOn = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: instCtrl,
                  enabled: !isSaving,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Instructions',
                    hintText: 'Take with water after food',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final dosage = dosageCtrl.text.trim();
                      if (name.isEmpty || dosage.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Medicine and dosage are required.'),
                          ),
                        );
                        return;
                      }
                      final scheduledFor = _nextOccurrence(time);
                      final stamp = DateTime.now().millisecondsSinceEpoch;
                      setDialogState(() => isSaving = true);
                      try {
                        final saved = await ref
                            .read(doseInstancesProvider.notifier)
                            .addDose(
                              DoseInstance(
                                id: 'dose-$stamp',
                                medicationId: 'med-$stamp',
                                medicineName: name,
                                dosage: dosage,
                                instructions: instCtrl.text.trim(),
                                scheduledFor: scheduledFor,
                                status: DoseStatus.scheduled,
                              ),
                              patientId: ref.read(patientProvider).id,
                            );
                        ref
                            .read(medicationsProvider.notifier)
                            .add(
                              MedicationModel(
                                id: saved.medicationId,
                                name: name,
                                dosage: dosage,
                                instructions: instCtrl.text.trim(),
                                hour: time.hour,
                                minute: time.minute,
                                startsOn: DateTime(
                                  scheduledFor.year,
                                  scheduledFor.month,
                                  scheduledFor.day,
                                ),
                              ),
                            );
                        if (!_isEveryDay(weekdays) || endsOn != null) {
                          await ref
                              .read(medicationsProvider.notifier)
                              .updateDays(
                                patientId: ref.read(patientProvider).id,
                                medicationId: saved.medicationId,
                                weekdays: weekdays.toList(),
                                endsOn: endsOn,
                              );
                          await refreshCareData(ref);
                        }
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        final startsToday =
                            scheduledFor.day == DateTime.now().day &&
                            (_isEveryDay(weekdays) ||
                                weekdays.contains(scheduledFor.weekday));
                        final timeLabel = time.format(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              !_isEveryDay(weekdays)
                                  ? '$name added for '
                                        '${describeWeekdays(weekdays)} at '
                                        '$timeLabel.'
                                  : startsToday
                                  ? '$name added. First dose today at '
                                        '$timeLabel.'
                                  : '$timeLabel has passed today, so the '
                                        'first dose of $name is tomorrow.',
                            ),
                          ),
                        );
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSaving = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(readableAuthError(error))),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    dosageCtrl.dispose();
    instCtrl.dispose();
  }

  /// Today at [time], or tomorrow if that time has already passed.
  DateTime _nextOccurrence(TimeOfDay time) {
    final now = DateTime.now();
    final atTime = DateTime(
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    return atTime.isBefore(now) ? atTime.add(const Duration(days: 1)) : atTime;
  }

  String _formatTime(BuildContext context, int hour, int minute) =>
      TimeOfDay(hour: hour, minute: minute).format(context);

  /// "Every day", or "Mon, Wed, Fri", plus "until 5 Dec" when it ends.
  String _scheduleLabel(BuildContext context, MedicationModel med) {
    final days = med.isEveryDay
        ? 'Every day'
        : describeWeekdays(med.weekdays.toSet());
    final end = med.endsOn;
    if (end == null) return days;
    final until = MaterialLocalizations.of(context).formatShortMonthDay(end);
    return '$days • until $until';
  }

  /// What to show next to a medication: today's dose status, or when its
  /// first dose is due.
  _Badge _medicationBadge(MedicationModel med, List<DoseInstance> todayDoses) {
    final dose = todayDoses.where((d) => d.medicationId == med.id).firstOrNull;
    if (dose != null) {
      return _Badge(
        _doseStatusLabel(dose.status),
        _doseStatusColor(dose.status),
        _doseStatusBackground(dose.status),
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startsOn = DateTime(
      med.startsOn.year,
      med.startsOn.month,
      med.startsOn.day,
    );
    return _Badge(
      startsOn.isAfter(today) ? 'Starts tomorrow' : 'No dose today',
      AppTheme.primaryColor,
      AppTheme.primaryContainer,
    );
  }

  DateTime? _parseScheduledTime(String value) {
    final now = DateTime.now();
    final match = RegExp(
      r'^(\d{1,2}):(\d{2})\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (match == null) return null;

    var hour = int.tryParse(match.group(1) ?? '') ?? 9;
    final minute = int.tryParse(match.group(2) ?? '') ?? 0;
    if (hour < 1 || hour > 12 || minute < 0 || minute > 59) return null;
    final period = (match.group(3) ?? 'AM').toUpperCase();
    if (hour == 12) hour = 0;
    if (period == 'PM') hour += 12;
    final scheduled = DateTime(now.year, now.month, now.day, hour, minute);
    return scheduled.isBefore(now)
        ? scheduled.add(const Duration(days: 1))
        : scheduled;
  }
}

String _doseStatusLabel(DoseStatus status) => switch (status) {
  DoseStatus.reportedTaken => 'Taken',
  DoseStatus.skipped => 'Skipped',
  DoseStatus.overdue => 'Overdue',
  DoseStatus.scheduled => 'Pending',
};

Color _doseStatusColor(DoseStatus status) => switch (status) {
  DoseStatus.reportedTaken => AppTheme.successGreen,
  DoseStatus.skipped => AppTheme.textSecondary,
  DoseStatus.overdue => AppTheme.alertRed,
  DoseStatus.scheduled => AppTheme.primaryColor,
};

Color _doseStatusBackground(DoseStatus status) => switch (status) {
  DoseStatus.reportedTaken => AppTheme.successGreenContainer,
  DoseStatus.skipped => const Color(0xFFEDEBF1),
  DoseStatus.overdue => AppTheme.alertRedContainer,
  DoseStatus.scheduled => AppTheme.primaryContainer,
};

const _weekdayShortNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

bool _isEveryDay(Set<int> weekdays) =>
    weekdays.isEmpty || weekdays.length == 7;

bool _sameDays(Set<int> chosen, List<int> saved) {
  if (_isEveryDay(chosen) && (saved.isEmpty || saved.toSet().length == 7)) {
    return true;
  }
  final savedSet = saved.toSet();
  return chosen.length == savedSet.length && chosen.containsAll(savedSet);
}

/// "Weekdays", "Weekends" or a list like "Mon, Wed, Fri".
String describeWeekdays(Set<int> weekdays) {
  if (_isEveryDay(weekdays)) return 'every day';
  final sorted = weekdays.toList()..sort();
  if (sorted.join() == '12345') return 'Weekdays';
  if (sorted.join() == '67') return 'Weekends';
  return sorted.map((day) => _weekdayShortNames[day - 1]).join(', ');
}

/// Seven day chips. Nothing selected means every day.
class _DaysField extends StatelessWidget {
  const _DaysField({
    required this.weekdays,
    required this.enabled,
    required this.onChanged,
  });

  final Set<int> weekdays;
  final bool enabled;
  final ValueChanged<Set<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final everyDay = _isEveryDay(weekdays);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          everyDay ? 'Days: every day' : 'Days: ${describeWeekdays(weekdays)}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var day = 1; day <= 7; day++)
              Semantics(
                button: true,
                selected: !everyDay && weekdays.contains(day),
                label: _weekdayShortNames[day - 1],
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: !enabled
                      ? null
                      : () {
                          final next = {...weekdays};
                          if (!next.remove(day)) next.add(day);
                          onChanged(next.length == 7 ? <int>{} : next);
                        },
                  child: ExcludeSemantics(
                    child: _DayChip(
                      letter: _weekdayLetters[day - 1],
                      selected: everyDay || weekdays.contains(day),
                      muted: everyDay,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.letter,
    required this.selected,
    required this.muted,
  });

  final String letter;
  final bool selected;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final filled = selected && !muted;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled
            ? AppTheme.primaryColor
            : selected
            ? AppTheme.primaryContainer
            : Colors.transparent,
        border: Border.all(
          color: filled ? AppTheme.primaryColor : AppTheme.outlineColor,
        ),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: filled ? Colors.white : AppTheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

/// Optional last day of a course of medicine.
class _EndDateField extends StatelessWidget {
  const _EndDateField({
    required this.endsOn,
    required this.enabled,
    required this.onChanged,
  });

  final DateTime? endsOn;
  final bool enabled;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final end = endsOn;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: !enabled
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: end != null && !end.isBefore(today) ? end : today,
                firstDate: today,
                lastDate: today.add(const Duration(days: 730)),
                helpText: 'Last day to take it',
              );
              if (picked != null) onChanged(picked);
            },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Ends on',
          enabled: enabled,
          suffixIcon: end == null
              ? const Icon(Icons.event_rounded)
              : IconButton(
                  tooltip: 'No end date',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: enabled ? () => onChanged(null) : null,
                ),
        ),
        child: Text(
          end == null
              ? 'No end date'
              : MaterialLocalizations.of(context).formatMediumDate(end),
        ),
      ),
    );
  }
}

class _Badge {
  const _Badge(this.label, this.color, this.background);

  final String label;
  final Color color;
  final Color background;
}

/// Shows a time and opens the system time picker when tapped.
class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.time,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TimeOfDay time;
  final bool enabled;
  final ValueChanged<TimeOfDay> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: !enabled
          ? null
          : () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: time,
                helpText: label,
              );
              if (picked != null) onChanged(picked);
            },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.access_time_rounded),
          enabled: enabled,
        ),
        child: Text(time.format(context)),
      ),
    );
  }
}

class _MedicationsHeader extends StatelessWidget {
  const _MedicationsHeader({
    required this.medicationCount,
    required this.todayDoses,
    required this.onAdd,
  });

  final int medicationCount;
  final List<DoseInstance> todayDoses;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final taken = todayDoses.where((d) => d.isReportedTaken).length;
    final overdue = todayDoses
        .where((d) => d.status == DoseStatus.overdue)
        .length;
    final pending = todayDoses
        .where((d) => d.status == DoseStatus.scheduled)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Medications',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    medicationCount == 1
                        ? '1 active medicine'
                        : '$medicationCount active medicines',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(23),
                ),
              ),
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Add'),
            ),
          ],
        ),
        if (todayDoses.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: 'Taken',
                  value: taken,
                  color: AppTheme.successGreen,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: 'Pending',
                  value: pending,
                  color: AppTheme.primaryColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: 'Overdue',
                  value: overdue,
                  color: AppTheme.alertRed,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.outlineColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: value == 0 ? AppTheme.textSecondary : color,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MedicationTile extends StatelessWidget {
  const _MedicationTile({
    required this.medication,
    required this.badge,
    required this.time,
    required this.schedule,
    required this.onEdit,
    required this.onStop,
  });

  final MedicationModel medication;
  final _Badge badge;
  final String time;
  final String schedule;
  final VoidCallback onEdit;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final space = time.indexOf(' ');
    final clock = space < 0 ? time : time.substring(0, space);
    final period = space < 0 ? '' : time.substring(space + 1);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onEdit,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppTheme.outlineColor),
            ),
            padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 62,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(
                        clock,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: AppTheme.onPrimaryContainer,
                        ),
                      ),
                      if (period.isNotEmpty)
                        Text(
                          period,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryColor,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        medication.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(
                            Icons.event_repeat_rounded,
                            size: 14,
                            color: AppTheme.primaryColor,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              schedule,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        medication.dosage,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      if (medication.instructions.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          medication.instructions,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badge.background,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          badge.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: badge.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<_MedicationAction>(
                  tooltip: 'Medication options for ${medication.name}',
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: AppTheme.textSecondary,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _MedicationAction.edit:
                        onEdit();
                      case _MedicationAction.deactivate:
                        onStop();
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _MedicationAction.edit,
                      child: Row(
                        children: [
                          Icon(
                            Icons.edit_outlined,
                            color: AppTheme.primaryColor,
                          ),
                          SizedBox(width: 10),
                          Text('Edit details'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: _MedicationAction.deactivate,
                      child: Row(
                        children: [
                          Icon(
                            Icons.remove_circle_outline_rounded,
                            color: AppTheme.alertRed,
                          ),
                          SizedBox(width: 10),
                          Text('Stop medication'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyMedications extends StatelessWidget {
  const _EmptyMedications({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.outlineColor),
      ),
      child: Column(
        children: [
          const CircleAvatar(
            radius: 30,
            backgroundColor: AppTheme.primaryContainer,
            child: Icon(
              Icons.medication_outlined,
              color: AppTheme.primaryColor,
              size: 30,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'No medicines yet',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Add the first medicine to start daily reminders.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add medicine'),
          ),
        ],
      ),
    );
  }
}

/// The last 7 days at a glance: one dot per day, coloured by how many of
/// that day's doses were taken.
class _WeekHistory extends ConsumerWidget {
  const _WeekHistory();

  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(doseHistoryProvider).valueOrNull ?? const [];
    final recorded = days.fold<int>(
      0,
      (sum, day) => sum + day.taken + day.skipped + day.missed,
    );
    if (days.isEmpty || days.every((day) => day.total == 0)) {
      return const SizedBox.shrink();
    }
    final taken = days.fold<int>(0, (sum, day) => sum + day.taken);
    final percent = recorded == 0 ? null : (taken * 100 / recorded).round();

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.outlineColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Last 7 days',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (percent != null)
                Text(
                  '$percent% taken',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: percent >= 80
                        ? AppTheme.successGreen
                        : percent >= 50
                        ? AppTheme.warningOrange
                        : AppTheme.alertRed,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final day in days)
                Tooltip(
                  message: day.total == 0
                      ? 'No doses'
                      : '${day.taken} of ${day.total} taken',
                  child: Column(
                    children: [
                      _DayDot(day: day),
                      const SizedBox(height: 6),
                      Text(
                        _dayLetters[day.date.weekday - 1],
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.day});

  final DayAdherence day;

  @override
  Widget build(BuildContext context) {
    final Color color;
    final IconData? icon;
    if (day.total == 0) {
      color = AppTheme.outlineColor;
      icon = null;
    } else if (day.missed > 0) {
      color = AppTheme.alertRed;
      icon = Icons.close_rounded;
    } else if (day.taken == day.total) {
      color = AppTheme.successGreen;
      icon = Icons.check_rounded;
    } else if (day.pending > 0) {
      color = AppTheme.primaryColor;
      icon = null;
    } else {
      color = AppTheme.warningOrange;
      icon = Icons.remove_rounded;
    }
    final filled = day.total > 0 && day.pending == 0;
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: filled ? color : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: icon == null ? null : Icon(icon, size: 18, color: Colors.white),
    );
  }
}
