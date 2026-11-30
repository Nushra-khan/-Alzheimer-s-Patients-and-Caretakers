import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_chrome.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/app_state.dart';

class AlertsScreen extends ConsumerStatefulWidget {
  const AlertsScreen({super.key});

  @override
  ConsumerState<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends ConsumerState<AlertsScreen> {
  AlertStatus? _statusFilter; // null = all

  @override
  Widget build(BuildContext context) {
    final alerts = ref.watch(alertsProvider);
    final caregiver = ref.watch(currentCaregiverProvider);
    final filteredAlerts = _statusFilter == null
        ? alerts
        : alerts.where((a) => a.status == _statusFilter).toList();

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Status Filter Chips Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              color: AppTheme.backgroundLight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('All (${alerts.length})'),
                      selected: _statusFilter == null,
                      selectedColor: AppTheme.primaryContainer,
                      onSelected: (selected) {
                        setState(() {
                          _statusFilter = null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text(
                        'Active (${alerts.where((a) => a.status == AlertStatus.active).length})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      selectedColor: AppTheme.alertRedContainer,
                      selected: _statusFilter == AlertStatus.active,
                      onSelected: (selected) {
                        setState(() {
                          _statusFilter = selected ? AlertStatus.active : null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text(
                        'Acknowledged (${alerts.where((a) => a.status == AlertStatus.acknowledged).length})',
                      ),
                      selected: _statusFilter == AlertStatus.acknowledged,
                      selectedColor: AppTheme.warningOrangeContainer,
                      onSelected: (selected) {
                        setState(() {
                          _statusFilter = selected
                              ? AlertStatus.acknowledged
                              : null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text(
                        'Resolved (${alerts.where((a) => a.status == AlertStatus.resolved).length})',
                      ),
                      selected: _statusFilter == AlertStatus.resolved,
                      selectedColor: AppTheme.successGreenContainer,
                      onSelected: (selected) {
                        setState(() {
                          _statusFilter = selected
                              ? AlertStatus.resolved
                              : null;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            // Alerts Feed List
            Expanded(
              child: filteredAlerts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(
                            Icons.check_circle_outline,
                            size: 64,
                            color: AppTheme.successGreen,
                          ),
                          SizedBox(height: 14),
                          Text(
                            'No alerts',
                            style: TextStyle(
                              fontSize: 16,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: tabContentPadding(context),
                      itemCount: filteredAlerts.length,
                      itemBuilder: (ctx, index) {
                        final alert = filteredAlerts[index];
                        return _AlertCard(
                          alert: alert,
                          onAcknowledge: () async {
                            try {
                              await ref
                                  .read(alertsProvider.notifier)
                                  .acknowledgeAlert(alert.id, caregiver.name);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Alert acknowledged'),
                                ),
                              );
                            } catch (_) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Unable to update'),
                                ),
                              );
                            }
                          },
                          onResolve: () async {
                            try {
                              await ref
                                  .read(alertsProvider.notifier)
                                  .resolveAlert(alert.id);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Alert resolved')),
                              );
                            } catch (_) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Unable to update'),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  final AlertModel alert;
  final VoidCallback onAcknowledge;
  final VoidCallback onResolve;

  const _AlertCard({
    required this.alert,
    required this.onAcknowledge,
    required this.onResolve,
  });

  @override
  Widget build(BuildContext context) {
    Color cardBorderColor;
    Color iconBgColor;
    IconData alertIcon;

    switch (alert.type) {
      case AlertType.sos:
        alertIcon = Icons.warning_rounded;
        iconBgColor = AppTheme.alertRed;
        cardBorderColor = AppTheme.alertRed;
        break;
      case AlertType.safeZoneExit:
        alertIcon = Icons.location_off_rounded;
        iconBgColor = AppTheme.warningOrange;
        cardBorderColor = AppTheme.warningOrange;
        break;
      case AlertType.overdueDose:
        alertIcon = Icons.medication_liquid_rounded;
        iconBgColor = Colors.purple;
        cardBorderColor = Colors.purple.shade200;
        break;
      case AlertType.deviceOffline:
        alertIcon = Icons.wifi_off_rounded;
        iconBgColor = Colors.grey;
        cardBorderColor = Colors.grey;
        break;
      case AlertType.lowBattery:
        alertIcon = Icons.battery_alert_rounded;
        iconBgColor = AppTheme.warningOrange;
        cardBorderColor = AppTheme.warningOrange;
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: alert.status == AlertStatus.active
              ? cardBorderColor
              : Colors.grey.shade200,
          width: alert.status == AlertStatus.active ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Alert Header
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: iconBgColor.withValues(alpha: 0.15),
                  child: Icon(alertIcon, color: iconBgColor, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        alert.title,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${alert.patientName} • ${_formatTimeAgo(alert.timestamp)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _StatusBadge(status: alert.status),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Description
            Text(
              alert.description,
              style: const TextStyle(fontSize: 14, color: AppTheme.textPrimary),
            ),
            const SizedBox(height: 14),

            // Audit Detail Log
            if (alert.acknowledgedBy != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${alert.acknowledgedBy} • ${_formatTimeAgo(alert.acknowledgedAt!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Response Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (alert.status == AlertStatus.active) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onAcknowledge,
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text(
                      'Acknowledge',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ] else if (alert.status == AlertStatus.acknowledged) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.successGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onResolve,
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: const Text(
                      'Resolve',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ] else ...[
                  const Icon(
                    Icons.task_alt_rounded,
                    color: AppTheme.successGreen,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Resolved',
                    style: TextStyle(
                      color: AppTheme.successGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatTimeAgo(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class _StatusBadge extends StatelessWidget {
  final AlertStatus status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    String label;

    switch (status) {
      case AlertStatus.active:
        bg = AppTheme.alertRedContainer;
        fg = AppTheme.alertRed;
        label = 'ACTIVE';
        break;
      case AlertStatus.acknowledged:
        bg = AppTheme.warningOrangeContainer;
        fg = AppTheme.warningOrange;
        label = 'ACKNOWLEDGED';
        break;
      case AlertStatus.resolved:
        bg = AppTheme.successGreenContainer;
        fg = AppTheme.successGreen;
        label = 'RESOLVED';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }
}
