import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/app_chrome.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/app_state.dart';
import '../../profile/profile_avatar.dart';

/// Caregiver Home. Answers two questions at a glance: where things stand with
/// the patient, and what needs doing. Full details live in the other tabs.
class CaregiverDashboardScreen extends ConsumerWidget {
  const CaregiverDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patient = ref.watch(patientProvider);
    final status = _PatientStatus.of(
      patient: patient,
      safeZone: ref.watch(safeZoneProvider),
      loadFailed: ref.watch(locationLoadFailedProvider),
    );

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => _refresh(context, ref),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: tabContentPadding(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _UrgentAlerts(),
                _StatusPanel(patient: patient, status: status),
                const SizedBox(height: 16),
                _MedicinesToday(doses: ref.watch(doseInstancesProvider)),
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
}

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} hr ago';
  return diff.inDays == 1 ? '1 day ago' : '${diff.inDays} days ago';
}

// ---------- Alerts ----------

/// Shows every critical alert in full. Without one, shows only the newest
/// alert. Any others are one tap away on the Alerts tab.
class _UrgentAlerts extends ConsumerWidget {
  const _UrgentAlerts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool isCritical(AlertModel alert) =>
        alert.severity == AlertSeverity.critical || alert.type == AlertType.sos;
    final active =
        ref
            .watch(alertsProvider)
            .where((alert) => alert.status == AlertStatus.active)
            .toList()
          ..sort((a, b) {
            // SOS comes first, then the newest.
            final aSos = a.type == AlertType.sos;
            final bSos = b.type == AlertType.sos;
            if (aSos != bSos) return aSos ? -1 : 1;
            return b.timestamp.compareTo(a.timestamp);
          });
    if (active.isEmpty) return const SizedBox.shrink();

    final critical = active.where(isCritical).toList();
    final shown = critical.isNotEmpty ? critical : [active.first];
    final more = active.length - shown.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, alert) in shown.indexed) ...[
            if (index > 0) const SizedBox(height: 12),
            _AlertBanner(alert: alert, critical: isCritical(alert)),
          ],
          if (more > 0)
            TextButton(
              onPressed: () => context.go('/caregiver/alerts'),
              child: Text(
                more == 1 ? 'See 1 more alert' : 'See $more more alerts',
              ),
            ),
        ],
      ),
    );
  }
}

class _AlertBanner extends ConsumerWidget {
  const _AlertBanner({required this.alert, required this.critical});

  final AlertModel alert;
  final bool critical;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = critical ? Colors.white : AppTheme.textPrimary;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: critical ? AppTheme.alertRed : AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            alert.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: text,
            ),
          ),
          const SizedBox(height: 4),
          Text(alert.description, style: TextStyle(fontSize: 15, color: text)),
          const SizedBox(height: 4),
          Text(
            _timeAgo(alert.timestamp),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: critical ? Colors.white : AppTheme.warningOrange,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: critical ? Colors.white : AppTheme.warningOrange,
              foregroundColor: critical ? AppTheme.alertRed : Colors.white,
            ),
            onPressed: () => _acknowledge(context, ref),
            child: const Text('Acknowledge'),
          ),
        ],
      ),
    );
  }

  Future<void> _acknowledge(BuildContext context, WidgetRef ref) async {
    // The banner disappears once acknowledged, so find this first.
    final messenger = ScaffoldMessenger.of(context);
    final caregiverName = ref.read(currentCaregiverProvider).name;
    try {
      await ref
          .read(alertsProvider.notifier)
          .acknowledgeAlert(alert.id, caregiverName);
      messenger.showSnackBar(
        const SnackBar(content: Text('Alert acknowledged')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not acknowledge the alert. Try again.'),
        ),
      );
    }
  }
}

// ---------- Patient status ----------

/// The one thing to know about the patient's location right now.
class _PatientStatus {
  const _PatientStatus({
    required this.headline,
    required this.detail,
    required this.color,
    this.action = 'Open map',
  });

  final String headline;
  final String detail;

  /// The whole panel's color. The words always say the same thing.
  final Color color;
  final String action;

  factory _PatientStatus.of({
    required PatientModel patient,
    required SafeZoneModel safeZone,
    required bool loadFailed,
  }) {
    if (loadFailed) {
      return const _PatientStatus(
        headline: "Couldn't load location",
        detail: 'Pull down to try again.',
        color: AppTheme.warningOrange,
      );
    }
    if (!patient.locationSharingEnabled) {
      return const _PatientStatus(
        headline: 'Location sharing is off',
        detail: "Turn on Share location in Settings on the patient's phone.",
        color: AppTheme.plum,
      );
    }
    if (patient.lastSyncTime == null) {
      return const _PatientStatus(
        headline: 'No location updates yet',
        detail: "Check that the patient's phone is on and can use location.",
        color: AppTheme.plum,
      );
    }
    if (!patient.isDeviceOnline) {
      return const _PatientStatus(
        headline: 'Phone is offline',
        detail: "We don't know where the patient is now.",
        color: AppTheme.plum,
      );
    }
    if (safeZone.id.isEmpty) {
      return const _PatientStatus(
        headline: 'No safe zone yet',
        detail: 'Set one to get an alert when the patient leaves it.',
        color: AppTheme.warningOrange,
        action: 'Set up safe zone',
      );
    }
    // A new or moved zone has no inside/outside reading until the patient's
    // phone sends its next location.
    if (patient.safeZoneStatus == SafeZoneStatus.unknown) {
      return const _PatientStatus(
        headline: 'Checking the safe zone',
        detail: "Waiting for the next location from the patient's phone.",
        color: AppTheme.warningOrange,
      );
    }
    if (safeZone.isPatientInside) {
      return _PatientStatus(
        headline: 'Inside the safe zone',
        detail: safeZone.name,
        color: AppTheme.successGreen,
      );
    }
    return _PatientStatus(
      headline: 'Outside the safe zone',
      detail: patient.lastKnownLocationName,
      color: AppTheme.alertRed,
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.patient, required this.status});

  final PatientModel patient;
  final _PatientStatus status;

  @override
  Widget build(BuildContext context) {
    final lastSync = patient.lastSyncTime;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: status.color,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProfileAvatar(
                name: patient.name,
                photoUrl: patient.photoUrl,
                radius: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  patient.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            status.headline,
            style: const TextStyle(
              fontSize: 30,
              height: 1.12,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            status.detail,
            style: const TextStyle(fontSize: 16, color: Colors.white),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              _batteryFact(),
              _Fact(
                icon: Icons.schedule_rounded,
                label: lastSync == null
                    ? 'Never updated'
                    : 'Updated ${_timeAgo(lastSync)}',
              ),
            ],
          ),
          const SizedBox(height: 18),
          OutlinedButton(
            style: OutlinedButton.styleFrom(side: BorderSide.none),
            onPressed: () => context.go('/caregiver/location'),
            child: Text(status.action),
          ),
        ],
      ),
    );
  }

  Widget _batteryFact() {
    final level = patient.batteryLevel;
    if (level == null) {
      return const _Fact(
        icon: Icons.battery_unknown_rounded,
        label: 'Battery unknown',
      );
    }
    // Battery arrives with the location, so it can be just as old.
    final lastSync = patient.lastSyncTime;
    final isOld =
        !patient.isDeviceOnline ||
        lastSync == null ||
        DateTime.now().difference(lastSync) > const Duration(minutes: 20);
    final isLow = level <= 20;
    return _Fact(
      icon: isLow ? Icons.battery_alert_rounded : Icons.battery_std_rounded,
      label: switch ((isOld, isLow)) {
        (true, true) => 'Battery was low, $level%',
        (true, false) => 'Battery was $level%',
        (false, true) => 'Battery low, $level%',
        (false, false) => 'Battery $level%',
      },
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: Colors.white),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------- Medicines ----------

/// Today's progress, and only the doses that still need attention: every
/// dose whose time has passed, plus the next ones due.
class _MedicinesToday extends StatelessWidget {
  const _MedicinesToday({required this.doses});

  final List<DoseInstance> doses;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final sorted = [...doses]
      ..sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
    final taken = sorted.where((dose) => dose.isReportedTaken).length;
    final skipped = sorted.where((dose) => dose.isSkipped).length;
    final pending = sorted.where((dose) => dose.isPending).toList();

    bool needsAttention(DoseInstance dose) =>
        dose.status == DoseStatus.overdue || !dose.scheduledFor.isAfter(now);
    final upcoming = pending.where((dose) => !needsAttention(dose)).toList();
    final shown = [
      ...pending.where(needsAttention),
      // Several medicines can be due at the same time.
      ...upcoming.where(
        (dose) =>
            dose.scheduledFor.isAtSameMomentAs(upcoming.first.scheduledFor),
      ),
    ];

    final String summary;
    if (sorted.isEmpty) {
      summary = 'Nothing due today';
    } else if (skipped == 0) {
      summary = '$taken of ${sorted.length} taken';
    } else {
      summary = '$taken of ${sorted.length} taken, $skipped skipped';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Medicines today',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: const TextStyle(fontSize: 16, color: AppTheme.textSecondary),
          ),
          if (sorted.isNotEmpty) ...[
            const SizedBox(height: 12),
            // One bar per dose. The text above says the same thing.
            ExcludeSemantics(
              child: Row(
                children: [
                  for (final (index, dose) in sorted.indexed) ...[
                    if (index > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: switch (dose.status) {
                            DoseStatus.reportedTaken => AppTheme.successGreen,
                            DoseStatus.skipped => AppTheme.textSecondary,
                            DoseStatus.overdue => AppTheme.alertRed,
                            DoseStatus.scheduled => AppTheme.outlineColor,
                          },
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          for (final (index, dose) in shown.indexed) ...[
            SizedBox(height: index == 0 ? 18 : 12),
            if (index > 0) ...[
              const Divider(height: 1),
              const SizedBox(height: 12),
            ],
            _DoseRow(dose: dose, now: now),
          ],
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => context.go('/caregiver/schedules'),
            child: const Text('See schedule'),
          ),
        ],
      ),
    );
  }
}

class _DoseRow extends StatelessWidget {
  const _DoseRow({required this.dose, required this.now});

  final DoseInstance dose;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay.fromDateTime(dose.scheduledFor).format(context);
    final (label, color) = dose.status == DoseStatus.overdue
        ? ('Overdue since $time', AppTheme.alertRed)
        : dose.scheduledFor.isAfter(now)
        ? ('Due at $time', AppTheme.primaryDark)
        : ('Was due at $time', AppTheme.warningOrange);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dose.medicineName,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text(
              dose.dosage,
              style: const TextStyle(
                fontSize: 15,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
