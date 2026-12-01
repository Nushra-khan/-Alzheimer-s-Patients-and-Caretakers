import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../repositories/care_repository.dart';

/// An SOS the server has not confirmed yet.
@immutable
class PendingSos {
  const PendingSos({
    required this.key,
    required this.patientId,
    required this.occurredAt,
  });

  factory PendingSos.decode(String value) {
    final json = jsonDecode(value) as Map<String, dynamic>;
    return PendingSos(
      key: json['key'] as String,
      patientId: json['patientId'] as String,
      occurredAt: DateTime.parse(json['occurredAt'] as String).toLocal(),
    );
  }

  /// Identifies this SOS on the server, so sending it twice makes one alert.
  final String key;

  /// Empty when Memora was opened offline and the patient is not known yet.
  final String patientId;
  final DateTime occurredAt;

  String encode() => jsonEncode({
    'key': key,
    'patientId': patientId,
    'occurredAt': occurredAt.toUtc().toIso8601String(),
  });
}

/// An SOS the server has confirmed.
@immutable
class SentSos {
  const SentSos({
    required this.alertId,
    required this.patientId,
    required this.occurredAt,
    required this.sentAt,
  });

  final String alertId;
  final String patientId;
  final DateTime occurredAt;
  final DateTime sentAt;
}

@immutable
class SosDelivery {
  const SosDelivery({
    this.pending,
    this.sending = false,
    this.failed = false,
    this.lastSent,
  });

  final PendingSos? pending;

  /// True while a request is on its way.
  final bool sending;

  /// True once an attempt to send [pending] has failed.
  final bool failed;

  final SentSos? lastSent;
}

/// Sends SOS alerts and keeps trying until the server confirms them.
///
/// The SOS is saved on the phone before it is sent, so it survives closing the
/// app. It can only be sent while Memora is running: it is retried on a timer,
/// when the app comes back to the front, and the next time Memora is opened.
/// Each account's SOS is saved separately and never sent by another account.
class SosOutbox extends StateNotifier<SosDelivery> {
  SosOutbox({
    this.repository,
    this.userId,
    this.active = true,
    this.onSent,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       super(const SosDelivery()) {
    if (active) {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(retryNow()));
      _loaded = _load();
    } else {
      _loaded = Future.value();
    }
  }

  static const attemptTimeout = Duration(seconds: 15);

  /// Asking for help again after this long is a new emergency. It replaces an
  /// unsent SOS, so caregivers do not see an old time and think it is over.
  static const newSosAfter = Duration(minutes: 5);

  /// A storage problem must never hold up an SOS.
  static const _storageTimeout = Duration(seconds: 2);

  static const _retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
    Duration(minutes: 1),
  ];

  /// Null in demo mode, where nothing is sent to a server.
  final CareRepository? repository;
  final String? userId;

  /// False when the signed-in person is not a patient.
  final bool active;
  final void Function(SentSos sent)? onSent;
  final DateTime Function() _now;

  late final Future<void> _loaded;
  AppLifecycleListener? _lifecycle;
  Timer? _retryTimer;
  Future<void>? _currentAttempt;
  int _attemptNumber = 0;
  int _failures = 0;

  /// An SOS created since the app opened that has never been tried. Any other
  /// SOS may have reached the server, even if no reply came back.
  String? _untriedKey;

  static String storageKey(String userId) => 'pending_sos_v1_$userId';

  /// Removes a saved SOS when its account is deleted.
  static Future<void> clearSaved(String userId) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(storageKey(userId));
    } catch (error) {
      debugPrint('Saved SOS could not be removed: $error');
    }
  }

  Future<void> _load() async {
    final user = userId;
    if (user == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(storageKey(user));
      if (saved == null || !mounted || state.pending != null) return;
      state = SosDelivery(
        pending: PendingSos.decode(saved),
        failed: true,
        lastSent: state.lastSent,
      );
      unawaited(_attempt());
    } catch (error) {
      debugPrint('Saved SOS could not be read: $error');
    }
  }

  /// Saves an SOS and tries to send it. Asking again soon after a failure
  /// retries the same SOS. Returns true once the server has confirmed it.
  Future<bool> trigger({required String patientId}) async {
    if (!active) return false;
    await _loaded.timeout(_storageTimeout, onTimeout: () {});
    if (!mounted) return false;

    final now = _now();
    var pending = state.pending;
    if (pending == null ||
        now.difference(pending.occurredAt).abs() >= newSosAfter) {
      pending = PendingSos(
        key: 'sos:${userId ?? patientId}:${now.microsecondsSinceEpoch}',
        patientId: patientId,
        occurredAt: now,
      );
      _untriedKey = pending.key;
      _failures = 0;
      state = SosDelivery(
        pending: pending,
        sending: state.sending,
        lastSent: state.lastSent,
      );
      await _save(pending).timeout(_storageTimeout, onTimeout: () {});
    }

    final key = pending.key;
    await _attempt();
    // That may have been an attempt already under way for an older SOS.
    if (mounted && state.pending?.key == key && _untriedKey == key) {
      await _attempt();
    }
    return mounted && state.pending?.key != key;
  }

  /// Tries again now instead of waiting for the next automatic retry.
  Future<void> retryNow() async {
    await _loaded;
    if (mounted && state.pending != null) await _attempt();
  }

  /// Stops trying to send the SOS. Returns false while a request is on its
  /// way, because it can no longer be stopped.
  Future<bool> cancel() async {
    final pending = state.pending;
    if (pending == null || state.sending) return false;
    _retryTimer?.cancel();
    _failures = 0;
    _untriedKey = null;
    state = SosDelivery(lastSent: state.lastSent);
    await _removeSaved(pending);
    return true;
  }

  Future<void> _attempt() =>
      _currentAttempt ??= _send().whenComplete(() => _currentAttempt = null);

  Future<void> _send() async {
    final pending = state.pending;
    if (!mounted || pending == null) return;
    _retryTimer?.cancel();
    final attempt = ++_attemptNumber;
    final untried = _untriedKey == pending.key;
    if (untried) _untriedKey = null;
    state = SosDelivery(
      pending: pending,
      sending: true,
      failed: state.failed,
      lastSent: state.lastSent,
    );

    final SentSos sent;
    try {
      sent = await _deliver(
        pending,
        attempt,
        checkFirst: !untried,
      ).timeout(attemptTimeout);
    } catch (error) {
      debugPrint('SOS not sent yet: $error');
      // Stops a request that timed out from going on to its next step, for
      // example after the patient has cancelled.
      _attemptNumber++;
      if (!mounted) return;
      state = SosDelivery(
        pending: state.pending,
        failed: true,
        lastSent: state.lastSent,
      );
      _scheduleRetry();
      return;
    }

    // If this fails, the next check finds the alert instead of repeating it.
    unawaited(_removeSaved(pending));
    if (!mounted) return;
    _failures = 0;
    // A newer SOS may have replaced this one while it was being sent.
    final newer = state.pending?.key == pending.key ? null : state.pending;
    try {
      // Update the alert list first, so screens can show its status.
      onSent?.call(sent);
    } catch (error) {
      debugPrint('SOS was sent, but the app was not updated: $error');
    }
    if (!mounted) return;
    state = SosDelivery(pending: newer, lastSent: sent);
    if (newer != null) _scheduleRetry();
  }

  Future<SentSos> _deliver(
    PendingSos pending,
    int attempt, {
    required bool checkFirst,
  }) async {
    void checkCurrent() {
      if (!mounted || attempt != _attemptNumber) {
        throw StateError('This attempt to send the SOS has ended.');
      }
    }

    SentSos sent(String alertId, String patientId) => SentSos(
      alertId: alertId,
      patientId: patientId,
      occurredAt: pending.occurredAt,
      sentAt: _now(),
    );

    final repository = this.repository;
    if (repository == null) {
      return sent(
        'alt-${pending.occurredAt.microsecondsSinceEpoch}',
        pending.patientId,
      );
    }
    var patientId = pending.patientId;
    if (patientId.isEmpty) {
      patientId = await repository.resolveAccessiblePatientId();
      checkCurrent();
    }
    if (checkFirst) {
      // Creating an SOS again marks it as new, even if a caregiver has
      // already responded. Never do that to one the server already has.
      final existing = await repository.findSos(
        patientId: patientId,
        idempotencyKey: pending.key,
      );
      if (existing != null) return sent(existing, patientId);
      checkCurrent();
    }
    final alertId = await repository.createSos(
      patientId: patientId,
      idempotencyKey: pending.key,
      occurredAt: pending.occurredAt,
    );
    return sent(alertId, patientId);
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final index = _failures.clamp(0, _retryDelays.length - 1);
    _failures++;
    _retryTimer = Timer(_retryDelays[index], () => unawaited(_attempt()));
  }

  Future<void> _save(PendingSos pending) async {
    final user = userId;
    if (user == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(storageKey(user), pending.encode());
    } catch (error) {
      debugPrint('SOS could not be saved: $error');
    }
  }

  /// Removes [pending], unless a newer SOS has been saved in its place.
  Future<void> _removeSaved(PendingSos pending) async {
    final user = userId;
    if (user == null) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(storageKey(user));
      if (saved == null || PendingSos.decode(saved).key != pending.key) return;
      await preferences.remove(storageKey(user));
    } catch (error) {
      debugPrint('Saved SOS could not be removed: $error');
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}
