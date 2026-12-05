import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/location/location_consent.dart';
import '../../core/location/location_permission.dart';
import '../../core/providers/app_state.dart';

/// Explains location sharing and asks the patient to agree, then asks Android
/// for permission. Returns true only when both were given. Closing the
/// explanation without choosing is not agreement.
Future<bool> agreeToShareLocation(BuildContext context, WidgetRef ref) =>
    _agree(
      context,
      consent: ref.read(locationConsentProvider.notifier),
      alreadyAgreed: ref.read(locationConsentProvider) == true,
      explanation: const _LocationDisclosureDialog(),
    );

/// The same for adding the patient's location to SOS texts. This is a
/// separate choice, because texts go to people outside Memora.
Future<bool> agreeToSosTextLocation(BuildContext context, WidgetRef ref) =>
    _agree(
      context,
      consent: ref.read(sosTextConsentProvider.notifier),
      alreadyAgreed: ref.read(sosTextConsentProvider) == true,
      explanation: const _SosTextDisclosureDialog(),
    );

Future<bool> _agree(
  BuildContext context, {
  required LocationConsentNotifier consent,
  required bool alreadyAgreed,
  required Widget explanation,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!alreadyAgreed) {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (_) => explanation,
    );
    if (agreed != true) return false;
  }

  final access = await requestLocationAccess();
  final help = locationAccessHelp(access);
  if (help != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(help.message),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Open settings',
            onPressed: () => help.openSettings(),
          ),
        ),
      );
    return false;
  }
  if (!context.mounted) return false;
  await consent.accept();
  return true;
}

class _LocationDisclosureDialog extends StatelessWidget {
  const _LocationDisclosureDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Share your location?'),
      content: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Memora collects your precise location to show your linked '
            'caregivers where you are and to alert them if you leave your '
            'safe zone, even when the app is in the background or not in use.',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
          SizedBox(height: 12),
          Text(
            "Your phone's battery level is sent with it. Your location "
            'history is stored online until you delete your account.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
          SizedBox(height: 12),
          Text(
            'If your location cannot be sent, Memora saves up to 12 hours of '
            'locations on this phone. It sends them later, so your caregivers '
            'can see where you were. Turning sharing off or signing out '
            'deletes any that have not been sent.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
          SizedBox(height: 12),
          Text(
            'You will see a notification while your location is being '
            'shared. You can turn sharing off in Settings at any time. SOS '
            'works without it, but your caregivers may not see where you are.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('I agree'),
        ),
      ],
    );
  }
}

class _SosTextDisclosureDialog extends StatelessWidget {
  const _SosTextDisclosureDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Add your location to SOS texts?'),
      content: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'When you press SOS or choose to text your contacts, Memora finds '
            'your precise location. It adds a map link, the time and the '
            'accuracy to the text.',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
          SizedBox(height: 12),
          Text(
            'Nothing is texted until you tap Send in your messages app. The '
            'text goes to all your emergency contacts through your phone '
            'company. They can keep or share it, and Memora cannot delete it. '
            'Opening the map link also shares the location with Google.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
          SizedBox(height: 12),
          Text(
            'This is separate from sharing your location with caregivers. You '
            'can turn it off in Settings at any time.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('I agree'),
        ),
      ],
    );
  }
}

/// Shown on Today when sharing is on for the account but the patient has not
/// agreed on this phone. It is a card, not a pop-up, so it never blocks SOS.
class LocationSharingPausedCard extends ConsumerWidget {
  const LocationSharingPausedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharing = ref.watch(
      patientProvider.select((patient) => patient.locationSharingEnabled),
    );
    final isDemo = ref.watch(careRepositoryProvider) == null;
    final consent = ref.watch(locationConsentProvider);
    if (isDemo || !sharing || consent != false) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Location sharing is paused',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Your caregivers cannot see where you are now. Read how sharing '
            'works, then choose.',
            style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () => agreeToShareLocation(context, ref),
            child: const Text('Review'),
          ),
        ],
      ),
    );
  }
}
