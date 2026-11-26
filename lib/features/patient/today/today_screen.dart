import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/app_state.dart';
import '../../auth/auth_service.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medications = ref.watch(doseInstancesProvider);
    final routines = ref.watch(routinesProvider);
    final recordedDoseCount = medications
        .where(
          (dose) =>
              dose.status == DoseStatus.reportedTaken ||
              dose.status == DoseStatus.skipped,
        )
        .length;

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _refresh(context, ref),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: 20.0,
              vertical: 16.0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TodayHeader(doses: medications),
                const SizedBox(height: 28),
                _SectionTitle(
                  title: 'Medicines',
                  trailing: medications.isEmpty
                      ? null
                      : '$recordedDoseCount of ${medications.length} done',
                ),
                const SizedBox(height: 14),
                if (medications.isEmpty)
                  const _EmptyMedicines()
                else
                  for (final group in _groupByPeriod(medications)) ...[
                    _PeriodLabel(period: group.period),
                    const SizedBox(height: 10),
                    for (final med in group.doses)
                      _MedicationCard(
                        medication: med,
                        onMarkTaken: () async {
                          try {
                            await ref
                                .read(doseInstancesProvider.notifier)
                                .reportDoseTaken(med.id);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${med.medicineName} marked as taken',
                                ),
                                backgroundColor: AppTheme.successGreen,
                              ),
                            );
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(readableAuthError(error))),
                            );
                          }
                        },
                        onSkip: () => _confirmSkipDose(context, ref, med),
                        onCorrect: () async {
                          try {
                            await ref
                                .read(doseInstancesProvider.notifier)
                                .correctDose(med.id);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Dose moved back to pending'),
                              ),
                            );
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(readableAuthError(error))),
                            );
                          }
                        },
                      ),
                    const SizedBox(height: 10),
                  ],

                const SizedBox(height: 22),

                _SectionTitle(
                  title: 'Routine',
                  trailing:
                      '${routines.where((r) => r.isCompleted).length} of '
                      '${routines.length} done',
                ),
                const SizedBox(height: 14),

                ...routines.map(
                  (routine) => _RoutineCard(
                    routine: routine,
                    onToggleCompleted: () async {
                      try {
                        await ref
                            .read(routinesProvider.notifier)
                            .toggleRoutine(routine.id);
                      } catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(readableAuthError(error))),
                        );
                      }
                    },
                  ),
                ),

                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    try {
      await refreshCareData(ref);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to refresh care information.')),
      );
    }
  }

  Future<void> _confirmSkipDose(
    BuildContext context,
    WidgetRef ref,
    DoseInstance dose,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Skip this dose?'),
        content: Text(
          '${dose.medicineName} will be recorded as skipped. You can undo '
          'this afterwards.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Skip dose'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(doseInstancesProvider.notifier).skipDose(dose.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Dose recorded as skipped')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(readableAuthError(error))));
    }
  }
}

// ---------------------------------------------------------------------------
// Medicines: header, grouping and cards
// ---------------------------------------------------------------------------

enum _Period { morning, afternoon, evening, night }

_Period _periodOf(DateTime time) {
  final hour = time.hour;
  if (hour < 12) return _Period.morning;
  if (hour < 17) return _Period.afternoon;
  if (hour < 21) return _Period.evening;
  return _Period.night;
}

List<({_Period period, List<DoseInstance> doses})> _groupByPeriod(
  List<DoseInstance> doses,
) {
  final sorted = [...doses]
    ..sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
  return [
    for (final period in _Period.values)
      if (sorted.any((d) => _periodOf(d.scheduledFor) == period))
        (
          period: period,
          doses: sorted
              .where((d) => _periodOf(d.scheduledFor) == period)
              .toList(),
        ),
  ];
}

enum _DoseState { upcoming, dueNow, late, taken, skipped }

_DoseState _stateOf(DoseInstance dose) {
  if (dose.isReportedTaken) return _DoseState.taken;
  if (dose.isSkipped) return _DoseState.skipped;
  if (dose.status == DoseStatus.overdue) return _DoseState.late;
  final minutes = DateTime.now().difference(dose.scheduledFor).inMinutes;
  if (minutes > 30) return _DoseState.late;
  if (minutes >= -30) return _DoseState.dueNow;
  return _DoseState.upcoming;
}

String _greeting() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class _TodayHeader extends StatelessWidget {
  const _TodayHeader({required this.doses});

  final List<DoseInstance> doses;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final done = doses
        .where((d) => d.isReportedTaken || d.isSkipped)
        .length;
    final taken = doses.where((d) => d.isReportedTaken).length;
    final pending = [...doses.where((d) => d.isPending)]
      ..sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
    final next = pending.isEmpty ? null : pending.first;
    final progress = doses.isEmpty ? 0.0 : done / doses.length;

    final String headline;
    final String detail;
    if (doses.isEmpty) {
      headline = 'Nothing to take today';
      detail = 'Enjoy your day';
    } else if (next == null) {
      headline = 'All done for today';
      detail = '$taken of ${doses.length} medicines taken';
    } else {
      headline = 'Next: ${next.medicineName}';
      detail = 'at ${TimeOfDay.fromDateTime(next.scheduledFor).format(context)}'
          ' • ${pending.length} left today';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _greeting(),
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppTheme.surfaceLight,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.outlineColor),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryColor.withValues(alpha: 0.06),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              SizedBox(
                width: 68,
                height: 68,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 7,
                        strokeCap: StrokeCap.round,
                        backgroundColor: AppTheme.primaryContainer,
                        color: next == null && doses.isNotEmpty
                            ? AppTheme.successGreen
                            : AppTheme.primaryColor,
                      ),
                    ),
                    next == null && doses.isNotEmpty
                        ? const Icon(
                            Icons.check_rounded,
                            color: AppTheme.successGreen,
                            size: 30,
                          )
                        : Text(
                            '$done/${doses.length}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
      ],
    );
  }
}

class _PeriodLabel extends StatelessWidget {
  const _PeriodLabel({required this.period});

  final _Period period;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (period) {
      _Period.morning => ('Morning', Icons.wb_twilight_rounded),
      _Period.afternoon => ('Afternoon', Icons.wb_sunny_outlined),
      _Period.evening => ('Evening', Icons.nights_stay_outlined),
      _Period.night => ('Night', Icons.bedtime_outlined),
    };
    return Row(
      children: [
        Icon(icon, size: 18, color: AppTheme.textSecondary),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSecondary,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}

class _EmptyMedicines extends StatelessWidget {
  const _EmptyMedicines();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.outlineColor),
      ),
      child: const Column(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppTheme.primaryContainer,
            child: Icon(
              Icons.medication_outlined,
              color: AppTheme.primaryColor,
              size: 30,
            ),
          ),
          SizedBox(height: 14),
          Text(
            'No medicines today',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 4),
          Text(
            'Your caregiver will add them here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _MedicationCard extends StatelessWidget {
  final DoseInstance medication;
  final VoidCallback onMarkTaken;
  final VoidCallback onSkip;
  final VoidCallback onCorrect;

  const _MedicationCard({
    required this.medication,
    required this.onMarkTaken,
    required this.onSkip,
    required this.onCorrect,
  });

  @override
  Widget build(BuildContext context) {
    final state = _stateOf(medication);
    final recorded = state == _DoseState.taken || state == _DoseState.skipped;
    final time = TimeOfDay.fromDateTime(medication.scheduledFor);
    final timeText = time.format(context);
    final spaceIndex = timeText.indexOf(' ');
    final clock = spaceIndex < 0 ? timeText : timeText.substring(0, spaceIndex);
    final period = spaceIndex < 0 ? '' : timeText.substring(spaceIndex + 1);

    final accent = switch (state) {
      _DoseState.taken => AppTheme.successGreen,
      _DoseState.skipped => AppTheme.textSecondary,
      _DoseState.late => AppTheme.alertRed,
      _DoseState.dueNow => AppTheme.warningOrange,
      _DoseState.upcoming => AppTheme.primaryColor,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: recorded ? const Color(0xFFFBFAFE) : AppTheme.surfaceLight,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: state == _DoseState.late
                ? AppTheme.alertRed.withValues(alpha: 0.45)
                : state == _DoseState.dueNow
                ? AppTheme.warningOrange.withValues(alpha: 0.45)
                : AppTheme.outlineColor,
            width: state == _DoseState.late || state == _DoseState.dueNow
                ? 1.5
                : 1,
          ),
          boxShadow: recorded
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.035),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Text(
                          clock,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: accent,
                            letterSpacing: -0.3,
                          ),
                        ),
                        if (period.isNotEmpty)
                          Text(
                            period,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: accent.withValues(alpha: 0.8),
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
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                medication.medicineName,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                  color: recorded
                                      ? AppTheme.textSecondary
                                      : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            _StateChip(state: state),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          medication.dosage,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        if (medication.instructions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.restaurant_menu_rounded,
                                  size: 15,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  medication.instructions,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.35,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (recorded)
                Row(
                  children: [
                    Icon(
                      state == _DoseState.taken
                          ? Icons.check_circle_rounded
                          : Icons.remove_circle_outline_rounded,
                      size: 18,
                      color: accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        state == _DoseState.taken
                            ? _takenLabel(context, medication.reportedAt)
                            : 'Skipped today',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 40),
                        foregroundColor: AppTheme.textSecondary,
                      ),
                      onPressed: onCorrect,
                      child: const Text('Undo'),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(96, 52),
                        foregroundColor: AppTheme.textSecondary,
                      ),
                      onPressed: onSkip,
                      child: const Text('Skip'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          backgroundColor: state == _DoseState.late
                              ? AppTheme.alertRed
                              : AppTheme.primaryColor,
                        ),
                        onPressed: onMarkTaken,
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Mark as taken'),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _takenLabel(BuildContext context, DateTime? at) => at == null
    ? 'Taken'
    : 'Taken at ${TimeOfDay.fromDateTime(at).format(context)}';

class _StateChip extends StatelessWidget {
  const _StateChip({required this.state});

  final _DoseState state;

  @override
  Widget build(BuildContext context) {
    final (String label, Color fg, Color bg)? style = switch (state) {
      _DoseState.taken => (
        'Taken',
        AppTheme.successGreen,
        AppTheme.successGreenContainer,
      ),
      _DoseState.skipped => (
        'Skipped',
        AppTheme.textSecondary,
        const Color(0xFFEDEBF1),
      ),
      _DoseState.late => (
        'Late',
        AppTheme.alertRed,
        AppTheme.alertRedContainer,
      ),
      _DoseState.dueNow => (
        'Due now',
        AppTheme.warningOrange,
        AppTheme.warningOrangeContainer,
      ),
      _DoseState.upcoming => null,
    };
    if (style == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: style.$3,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        style.$1,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: style.$2,
        ),
      ),
    );
  }
}

class _RoutineCard extends StatelessWidget {
  final dynamic routine;
  final VoidCallback onToggleCompleted;

  const _RoutineCard({required this.routine, required this.onToggleCompleted});

  @override
  Widget build(BuildContext context) {
    final bool isCompleted = routine.isCompleted;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isCompleted ? Colors.grey.shade100 : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCompleted ? Colors.grey.shade300 : Colors.grey.shade200,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: IconButton(
          icon: Icon(
            isCompleted
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            color: isCompleted ? AppTheme.successGreen : AppTheme.primaryColor,
            size: 32,
          ),
          onPressed: onToggleCompleted,
        ),
        title: Text(
          routine.title,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            decoration: isCompleted ? TextDecoration.lineThrough : null,
            color: isCompleted ? Colors.grey : AppTheme.textPrimary,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(routine.subtitle, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 2),
            Text(
              routine.time,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
