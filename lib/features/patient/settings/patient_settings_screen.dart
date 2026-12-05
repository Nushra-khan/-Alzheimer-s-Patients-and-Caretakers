import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/app_chrome.dart';
import '../../../app/theme.dart';
import '../../../core/providers/app_state.dart';
import '../../legal/legal.dart';
import '../location_disclosure.dart';
import '../../profile/account_settings_section.dart';
import '../../profile/profile_avatar.dart';

class PatientSettingsScreen extends ConsumerWidget {
  const PatientSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDemo = ref.watch(careRepositoryProvider) == null;
    final patient = ref.watch(patientProvider);
    final caregivers = ref.watch(caregiversProvider);

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: tabContentPadding(context),
          children: [
            // Profile Card Header
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Row(
                  children: [
                    ProfileAvatar(
                      name: patient.name,
                      photoUrl: patient.photoUrl,
                      radius: 32,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            patient.name,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Age: ${patient.age}',
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            children: [
                              _DeviceFact(
                                icon: Icons.battery_charging_full_rounded,
                                iconColor: patient.batteryLevel == null
                                    ? AppTheme.textSecondary
                                    : patient.batteryLevel! > 20
                                    ? AppTheme.successGreen
                                    : AppTheme.alertRed,
                                label: patient.batteryLevel == null
                                    ? 'Battery unavailable'
                                    : '${patient.batteryLevel}% Battery',
                              ),
                              _DeviceFact(
                                icon: patient.isDeviceOnline
                                    ? Icons.wifi_rounded
                                    : Icons.wifi_off_rounded,
                                iconColor: patient.isDeviceOnline
                                    ? AppTheme.successGreen
                                    : AppTheme.alertRed,
                                label: patient.isDeviceOnline
                                    ? 'Online'
                                    : 'Offline',
                                labelColor: patient.isDeviceOnline
                                    ? AppTheme.successGreen
                                    : AppTheme.alertRed,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.person_rounded,
                      color: AppTheme.primaryColor,
                    ),
                    title: const Text(
                      'My profile',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text('Photo, allergies, medical details'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/patient/profile-details'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.medical_information_rounded,
                      color: AppTheme.alertRed,
                    ),
                    title: const Text(
                      'Medical ID',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text('Show this to someone helping you'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/patient/medical-id'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Location Sharing Toggle Section
            const Text(
              'Location',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                value:
                    patient.locationSharingEnabled &&
                    (isDemo || ref.watch(locationConsentProvider) == true),
                activeThumbColor: AppTheme.primaryColor,
                title: const Text(
                  'Share location',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Your caregiver can see where you are. A notification '
                  'shows while sharing is on.',
                ),
                onChanged: (val) async {
                  if (val) {
                    if (!await agreeToShareLocation(context, ref)) return;
                  } else {
                    // Stops updates from this phone at once, even offline.
                    await ref.read(locationConsentProvider.notifier).withdraw();
                  }
                  if (!context.mounted) return;
                  try {
                    await ref
                        .read(patientProvider.notifier)
                        .setLocationSharing(val);
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Unable to update')),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                value: ref.watch(sosTextConsentProvider) == true,
                activeThumbColor: AppTheme.primaryColor,
                title: const Text(
                  'Add location to SOS texts',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Adds a map link to texts for your emergency contacts. You '
                  'still need to tap Send.',
                ),
                onChanged: (val) async {
                  if (val) {
                    await agreeToSosTextLocation(context, ref);
                  } else {
                    await ref.read(sosTextConsentProvider.notifier).withdraw();
                  }
                },
              ),
            ),
            const SizedBox(height: 24),

            // Approved Caregivers Section
            const Text(
              'Caregivers',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  ...caregivers.map(
                    (cg) => ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: AppTheme.primaryContainer,
                        child: Icon(
                          Icons.person_rounded,
                          color: AppTheme.primaryColor,
                        ),
                      ),
                      title: Text(
                        cg.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cg.relationship),
                          if (cg.isPrimary)
                            Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'PRIMARY',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primaryDark,
                                ),
                              ),
                            ),
                        ],
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove ${cg.name}',
                        color: AppTheme.alertRed,
                        onPressed: () => _confirmCaregiverRemoval(
                          context,
                          ref,
                          patientId: patient.id,
                          caregiverId: cg.id,
                          caregiverName: cg.name,
                        ),
                        icon: const Icon(Icons.person_remove_outlined),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.qr_code_rounded,
                      color: AppTheme.primaryColor,
                    ),
                    title: const Text(
                      'Caregiver code',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () => _showCaregiverCodeDialog(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            const LegalSection(),
            const SizedBox(height: 24),
            const AccountSettingsSection(),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  void _showCaregiverCodeDialog(BuildContext context, WidgetRef ref) {
    final repository = ref.read(careRepositoryProvider);
    if (repository == null) return;
    final invitation = repository.createCareInvitation();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Caregiver code'),
        content: FutureBuilder<({String token, DateTime expiresAt})>(
          future: invitation,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 90,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError || snapshot.data == null) {
              return const Text('Unable to create code');
            }
            final token = snapshot.data!.token;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectableText(
                  token,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 2,
                  ),
                ),
                IconButton(
                  tooltip: 'Copy',
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: token)),
                  icon: const Icon(Icons.copy_rounded),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCaregiverRemoval(
    BuildContext context,
    WidgetRef ref, {
    required String patientId,
    required String caregiverId,
    required String caregiverName,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove caregiver?'),
        content: Text(
          '$caregiverName will immediately lose access to your care information, alerts, and shared location.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.alertRed),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove access'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(caregiversProvider.notifier)
          .revokeAccess(patientId: patientId, caregiverId: caregiverId);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$caregiverName no longer has access.')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to remove caregiver. Please try again.'),
        ),
      );
    }
  }
}

class _DeviceFact extends StatelessWidget {
  const _DeviceFact({
    required this.icon,
    required this.iconColor,
    required this.label,
    this.labelColor,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: labelColor,
            ),
          ),
        ),
      ],
    );
  }
}
