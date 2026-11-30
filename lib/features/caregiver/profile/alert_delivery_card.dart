import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_config.dart';
import '../../../core/push/push_service.dart';

/// Shows whether SOS and other alerts will reach this phone, with buttons to
/// fix each setting and to send a test alert.
class AlertDeliveryCard extends StatefulWidget {
  const AlertDeliveryCard({super.key});

  @override
  State<AlertDeliveryCard> createState() => _AlertDeliveryCardState();
}

class _AlertDeliveryCardState extends State<AlertDeliveryCard>
    with WidgetsBindingObserver {
  final _push = PushService.instance;
  AlertDeliveryStatus _status = const AlertDeliveryStatus.unknown();
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Android settings: show the new state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    // Nothing to check on the phone when push is not part of this build.
    if (!AppConfig.hasFirebaseConfiguration) return;
    final status = await _push.status();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loading = false;
    });
  }

  Future<void> _sendTest() async {
    setState(() => _sending = true);
    final error = await _push.sendTest();
    if (!mounted) return;
    setState(() => _sending = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ??
              'Test alert sent. It should arrive within a few seconds. '
                  'Try it again with the app closed.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );

    if (!_push.isSupported) {
      return Card(
        shape: shape,
        child: const ListTile(
          leading: Icon(Icons.notifications_active_outlined),
          title: Text('Alerts appear in the app'),
          subtitle: Text('Phone notifications are available on Android.'),
        ),
      );
    }

    if (AppConfig.hasFirebaseConfiguration && _loading) {
      return Card(
        shape: shape,
        child: const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (!AppConfig.hasFirebaseConfiguration) {
      return Card(
        shape: shape,
        child: const ListTile(
          leading: Icon(
            Icons.notifications_off_outlined,
            color: AppTheme.alertRed,
          ),
          title: Text(
            'Phone notifications are not set up',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'This version of Memora was built without push notification '
            'settings. Keep Memora open to see alerts.',
          ),
        ),
      );
    }

    final s = _status;
    return Card(
      shape: shape,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CheckRow(
              ok: s.notificationsEnabled,
              title: 'Notifications allowed',
              okText: 'Memora can show alerts on this phone.',
              fixText: 'Turn on notifications so SOS alerts can reach you.',
              actionLabel: 'Turn on',
              onAction: () async {
                await _push.start(_pushClient());
                await _push.openEmergencyChannel();
              },
            ),
            _CheckRow(
              ok: s.registered,
              title: 'This phone is registered',
              okText: 'Alerts for your patients are sent to this phone.',
              fixText:
                  'Not registered yet. Check the internet connection, then '
                  'tap Retry.',
              actionLabel: 'Retry',
              onAction: () async {
                await _push.start(_pushClient());
                await _refresh();
              },
            ),
            _CheckRow(
              ok: s.emergencyBypassesDnd,
              optional: true,
              title: 'Heard in Do Not Disturb',
              okText: 'Emergency alerts ring even in Do Not Disturb.',
              fixText: s.dndAccess
                  ? 'Open the emergency alert settings and turn on '
                        '"Override Do Not Disturb".'
                  : 'Emergency alerts use your alarm sound. To be sure they '
                        'ring in Do Not Disturb, allow Memora there.',
              actionLabel: 'Allow',
              onAction: s.dndAccess
                  ? _push.openEmergencyChannel
                  : _push.openDndAccess,
            ),
            _CheckRow(
              ok: s.ignoringBatteryOptimizations,
              optional: true,
              title: 'No battery limits',
              okText: 'Your phone will not delay Memora alerts.',
              fixText:
                  'Some phones (like Samsung) delay alerts to save battery. '
                  'Find Memora and choose "Unrestricted" or "Don\'t optimize".',
              actionLabel: 'Open',
              onAction: _push.openBatterySettings,
            ),
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton.icon(
                onPressed: s.ready && !_sending ? _sendTest : null,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.campaign_rounded),
                label: const Text('Send test alert'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Supabase is set up by the time a signed-in caregiver sees this card.
SupabaseClient _pushClient() => Supabase.instance.client;

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.ok,
    required this.title,
    required this.okText,
    required this.fixText,
    required this.actionLabel,
    required this.onAction,
    this.optional = false,
  });

  final bool ok;
  final bool optional;
  final String title;
  final String okText;
  final String fixText;
  final String actionLabel;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    final color = ok
        ? AppTheme.primaryColor
        : optional
        ? Colors.orange.shade700
        : AppTheme.alertRed;
    return ListTile(
      leading: Icon(
        ok
            ? Icons.check_circle_rounded
            : optional
            ? Icons.info_rounded
            : Icons.error_rounded,
        color: color,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(ok ? okText : fixText),
      trailing: ok
          ? null
          : TextButton(onPressed: onAction, child: Text(actionLabel)),
    );
  }
}
