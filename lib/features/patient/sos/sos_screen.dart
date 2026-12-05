import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../app/app_chrome.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/app_state.dart';
import '../../../core/sos/sos_outbox.dart';
import '../../../core/sos/sos_text.dart';

class SosScreen extends ConsumerStatefulWidget {
  const SosScreen({super.key});

  @override
  ConsumerState<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends ConsumerState<SosScreen> {
  bool _isCountingDown = false;
  int _countdownSeconds = 5;
  Timer? _timer;

  /// The SOS sent while this screen is open, so it can show when a caregiver
  /// responds (alerts refresh live).
  SentSos? _sent;

  /// True for a few seconds while a location is found for the text.
  bool _preparingText = false;

  void _startSosCountdown() {
    // GPS can be slow, so start now in case a text is needed.
    ref.read(sosLocationFinderProvider)?.start();
    setState(() {
      _isCountingDown = true;
      _countdownSeconds = 5;
      _sent = null;
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds > 1) {
        setState(() {
          _countdownSeconds--;
        });
      } else {
        _timer?.cancel();
        _triggerFinalSos();
      }
    });
  }

  void _cancelSosCountdown() {
    _timer?.cancel();
    setState(() {
      _isCountingDown = false;
      _countdownSeconds = 5;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('SOS cancelled'),
        backgroundColor: Colors.black87,
      ),
    );
  }

  Future<void> _triggerFinalSos() async {
    // From here the SOS can no longer be stopped, so hide the cancel button.
    setState(() {
      _isCountingDown = false;
      _sent = null;
    });
    await ref
        .read(sosOutboxProvider.notifier)
        .trigger(patientId: ref.read(patientProvider).id);
  }

  Future<void> _confirmStopTrying() async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop sending this SOS?'),
        content: const Text(
          'Memora will stop trying to send it. If it has already reached your '
          'caregivers, they will still see it.',
          style: TextStyle(fontSize: 16, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Stop sending'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep trying'),
          ),
        ],
      ),
    );
    if (stop != true || !mounted) return;
    final stopped = await ref.read(sosOutboxProvider.notifier).cancel();
    if (!mounted) return;
    final delivery = ref.read(sosOutboxProvider);
    // If it was sent in the meantime, the screen already says so.
    if (!stopped && delivery.pending == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          stopped
              ? 'Memora stopped sending the SOS'
              : 'Memora is trying to send it right now. Try again in a moment.',
        ),
      ),
    );
  }

  /// Opens the phone's messaging app with a help message addressed to the
  /// emergency contacts. Works without internet over the mobile network.
  Future<void> _textContacts() async {
    if (_preparingText) return;
    final contacts = ref.read(emergencyContactsProvider);
    final patient = ref.read(patientProvider);
    final numbers = [
      for (final contact in contacts) contact.phone.replaceAll(' ', ''),
    ];
    if (numbers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No emergency contacts are available. Use your Phone app to call.',
          ),
        ),
      );
      return;
    }
    PatientLocation? location;
    final finder = ref.read(sosLocationFinderProvider);
    if (finder != null) {
      setState(() => _preparingText = true);
      location = await finder.find();
      if (!mounted) return;
      setState(() => _preparingText = false);
    }
    final message = Uri.encodeComponent(
      buildSosText(
        // The name is only a placeholder until the patient has been loaded.
        name: patient.id.isEmpty ? '' : patient.name,
        // Checked again, in case the patient turned it off while waiting.
        includeLocation:
            finder != null && ref.read(sosTextConsentProvider) == true,
        location: location,
        now: DateTime.now(),
      ),
    );
    final opened = await launchUrl(
      Uri.parse('sms:${numbers.join(',')}?body=$message'),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open messages. Call instead.')),
      );
    }
  }

  Future<void> _openDialer() async {
    final opened = await launchUrl(
      Uri.parse('tel:'),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Open your Phone app to call someone.')),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final emergencyContacts = ref.watch(emergencyContactsProvider);
    final delivery = ref.watch(sosOutboxProvider);
    ref.listen(sosOutboxProvider, (previous, next) {
      // Also shows an SOS that was sent later, after the first try failed.
      if (next.lastSent != null && next.lastSent != previous?.lastSent) {
        setState(() => _sent = next.lastSent);
      }
    });
    final pending = delivery.pending;
    final sent = _sent;
    final sentAlert = sent == null
        ? null
        : ref
              .watch(alertsProvider)
              .where((alert) => alert.id == sent.alertId)
              .firstOrNull;
    final caregiverResponded =
        sentAlert != null && sentAlert.status != AlertStatus.active;

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: tabContentPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Emergency Header Notice
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppTheme.alertRedContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.alertRed, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.alertRed.withValues(alpha: 0.15),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: const [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: AppTheme.alertRed,
                      size: 38,
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'SOS',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.onAlertRedContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // SOS Main Interactive Section
              Center(
                child: Column(
                  children: [
                    if (_isCountingDown) ...[
                      // Countdown Overlay UI
                      Container(
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          color: AppTheme.alertRedContainer,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.alertRed,
                            width: 5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.alertRed.withValues(alpha: 0.3),
                              blurRadius: 20,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$_countdownSeconds',
                              style: const TextStyle(
                                fontSize: 64,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.alertRed,
                              ),
                            ),
                            const Text(
                              'Sending SOS...',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.alertRed,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black87,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(240, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _cancelSosCountdown,
                        icon: const Icon(Icons.cancel_rounded, size: 28),
                        label: const Text(
                          'CANCEL SOS',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ] else if (pending != null) ...[
                      _PendingSosStatus(
                        delivery: delivery,
                        pressedAt: _formatTimestamp(pending.occurredAt),
                        onText: _preparingText ? null : _textContacts,
                        onSendNow: _triggerFinalSos,
                        onStop: _confirmStopTrying,
                      ),
                    ] else if (sent != null) ...[
                      // Sent Status UI
                      Container(
                        width: 190,
                        height: 190,
                        decoration: BoxDecoration(
                          color: AppTheme.successGreenContainer,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.successGreen,
                            width: 3,
                          ),
                        ),
                        child: const Icon(
                          Icons.mark_email_read_rounded,
                          size: 96,
                          color: AppTheme.successGreen,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'SOS sent',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.successGreen,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        sent.sentAt.difference(sent.occurredAt).inMinutes < 1
                            ? 'Sent at ${_formatTimestamp(sent.sentAt)}'
                            : 'You asked for help at '
                                  '${_formatTimestamp(sent.occurredAt)}.\n'
                                  'Sent at ${_formatTimestamp(sent.sentAt)}.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _ResponseStatus(responded: caregiverResponded),
                      const SizedBox(height: 20),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(220, 48),
                        ),
                        onPressed: _preparingText ? null : _textContacts,
                        icon: const Icon(Icons.sms_outlined),
                        label: Text(
                          _preparingText
                              ? 'Finding your location...'
                              : 'Also text my contacts',
                        ),
                      ),
                      const SizedBox(height: 8),
                      const _TapSendHint(),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _startSosCountdown,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Send again'),
                      ),
                    ] else ...[
                      // Idle Huge Accessible SOS Button
                      GestureDetector(
                        onTap: _startSosCountdown,
                        child: Container(
                          width: 230,
                          height: 230,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFEF5350), Color(0xFFC62828)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.alertRed.withValues(
                                  alpha: 0.45,
                                ),
                                blurRadius: 24,
                                spreadRadius: 6,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.touch_app_rounded,
                                color: Colors.white,
                                size: 52,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'SOS',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: 1.2,
                                  height: 1.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Tap for help',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // Medical ID for a stranger or paramedic who is helping.
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.alertRed,
                  side: const BorderSide(color: AppTheme.alertRed, width: 2),
                  minimumSize: const Size(double.infinity, 60),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => context.push('/patient/medical-id'),
                icon: const Icon(Icons.medical_information_rounded, size: 28),
                label: const Text(
                  'Show my Medical ID',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
              ),

              const SizedBox(height: 28),

              // Emergency Direct Phone Call Section
              const Text(
                'Call',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 14),

              // Contacts cannot be loaded if Memora was opened offline.
              if (emergencyContacts.isEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 56),
                  ),
                  onPressed: _openDialer,
                  icon: const Icon(Icons.dialpad_rounded),
                  label: const Text('Open Phone app'),
                ),
              ...emergencyContacts.map(
                (contact) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.outlineColor),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: _CallContactTile(contact: contact),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final time =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    // An SOS saved on the phone can be from an earlier day.
    return DateUtils.isSameDay(dt, DateTime.now())
        ? time
        : '$time on ${dt.day}/${dt.month}';
  }
}

/// An emergency contact with a call button. With large text the button moves
/// below, so names and phone numbers are not split in the middle.
class _CallContactTile extends StatelessWidget {
  const _CallContactTile({required this.contact});

  final EmergencyContact contact;

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    final name = Text(
      contact.name,
      style: const TextStyle(
        color: AppTheme.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.bold,
      ),
    );
    final details = Text('${contact.relationship}\n${contact.phone}');
    final callButton = ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppTheme.successGreen,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        minimumSize: Size(76, large ? 56 : 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () => _call(context),
      icon: const Icon(Icons.call, size: 18),
      label: const Text('CALL', style: TextStyle(fontWeight: FontWeight.bold)),
    );

    if (large) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            name,
            const SizedBox(height: 4),
            details,
            const SizedBox(height: 12),
            callButton,
          ],
        ),
      );
    }
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: const CircleAvatar(
        backgroundColor: AppTheme.primaryContainer,
        radius: 24,
        child: Icon(Icons.phone_rounded, color: AppTheme.primaryColor),
      ),
      title: name,
      subtitle: details,
      trailing: callButton,
    );
  }

  Future<void> _call(BuildContext context) async {
    final phone = contact.phone.replaceAll(' ', '');
    final opened = await launchUrl(
      Uri(scheme: 'tel', path: phone),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unable to call')));
    }
  }
}

/// Shown until the server confirms the SOS. Never suggests that help is
/// coming, because caregivers may not know yet.
class _PendingSosStatus extends StatelessWidget {
  const _PendingSosStatus({
    required this.delivery,
    required this.pressedAt,
    required this.onText,
    required this.onSendNow,
    required this.onStop,
  });

  final SosDelivery delivery;
  final String pressedAt;

  /// Null while a location is being found for the text.
  final VoidCallback? onText;
  final VoidCallback onSendNow;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final failed = delivery.failed;
    return Column(
      children: [
        if (failed)
          const Icon(Icons.wifi_off_rounded, size: 72, color: AppTheme.alertRed)
        else
          const SizedBox(
            width: 72,
            height: 72,
            child: CircularProgressIndicator(
              strokeWidth: 6,
              color: AppTheme.alertRed,
            ),
          ),
        const SizedBox(height: 20),
        Semantics(
          liveRegion: true,
          child: Text(
            failed ? 'SOS not sent yet' : 'Sending SOS...',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: AppTheme.alertRed,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          failed
              ? 'You asked for help at $pressedAt. Your caregivers may not '
                    'know yet.\n\nCall or text someone now. Keep Memora open, '
                    'and it will keep trying.'
              : 'If you need help right now, call or text someone.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 17,
            height: 1.4,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.alertRed,
            minimumSize: const Size(double.infinity, 56),
          ),
          onPressed: onText,
          icon: const Icon(Icons.sms_rounded),
          label: Text(
            onText == null ? 'Finding your location...' : 'Text my contacts',
          ),
        ),
        const SizedBox(height: 8),
        const _TapSendHint(),
        if (failed) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 56),
            ),
            onPressed: delivery.sending ? null : onSendNow,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(delivery.sending ? 'Trying now...' : 'Try again now'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: delivery.sending ? null : onStop,
            child: const Text('Stop sending'),
          ),
        ],
      ],
    );
  }
}

/// Memora opens the text but cannot send it.
class _TapSendHint extends StatelessWidget {
  const _TapSendHint();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Your messages app will open. Tap Send there.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
    );
  }
}

/// Tells the patient whether a caregiver has seen their SOS yet.
class _ResponseStatus extends StatelessWidget {
  const _ResponseStatus({required this.responded});

  final bool responded;

  @override
  Widget build(BuildContext context) {
    final color = responded ? AppTheme.successGreen : AppTheme.warningOrange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: responded
            ? AppTheme.successGreenContainer
            : AppTheme.warningOrangeContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (responded)
            Icon(Icons.check_circle_rounded, color: color, size: 26)
          else
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
            ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              responded
                  ? 'A caregiver has seen your SOS. Help is on the way.'
                  : 'Waiting for a caregiver to respond...',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
