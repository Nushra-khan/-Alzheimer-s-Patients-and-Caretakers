import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_config.dart';
import 'reminder_plan.dart';

/// Schedules medicine and routine reminders on the patient's phone. They
/// are stored by Android, so they appear on time even when the app is
/// closed or there is no internet, and survive a phone restart.
class ReminderService {
  ReminderService._();

  static final instance = ReminderService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  bool _askedPermission = false;
  String _scheduledSignature = '';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'memora_reminders',
      'Medicine and routine reminders',
      channelDescription: 'Reminders to take medicines and do daily routines',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
  );

  Future<void> _initialize() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(AppConfig.careTimezone));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Replaces the scheduled reminders with [plan]. Does nothing when the
  /// plan has not changed since the last call.
  Future<void> sync(List<PlannedReminder> plan) async {
    final signature = plan.map((reminder) => reminder.signature).join('\n');
    if (signature == _scheduledSignature) return;
    await (_ready ??= _initialize());
    if (!_askedPermission) {
      _askedPermission = true;
      await _android?.requestNotificationsPermission();
    }
    // Exact timing needs a permission the user may turn off; fall back to
    // Android's slightly flexible timing instead of failing.
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    await _cancelScheduled();
    final now = tz.TZDateTime.now(tz.local);
    for (final reminder in plan) {
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: _nextTime(reminder, now),
        notificationDetails: _details,
        androidScheduleMode: mode,
        matchDateTimeComponents: reminder.repeatsWeekly
            ? DateTimeComponents.dayOfWeekAndTime
            : reminder.repeatsDaily
            ? DateTimeComponents.time
            : null,
      );
    }
    _scheduledSignature = signature;
  }

  /// Removes every scheduled reminder, for example when signing out.
  Future<void> clear() async {
    _scheduledSignature = '';
    await (_ready ??= _initialize());
    await _cancelScheduled();
  }

  /// Cancels only scheduled reminders, never the location-sharing
  /// notification that is currently showing.
  Future<void> _cancelScheduled() async {
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      await _plugin.cancel(id: request.id);
    }
  }

  static tz.TZDateTime _nextTime(PlannedReminder reminder, tz.TZDateTime now) {
    final at = reminder.at;
    if (at != null) return tz.TZDateTime.from(at, tz.local);
    var next = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      reminder.hour!,
      reminder.minute!,
    );
    final weekday = reminder.weekday;
    if (weekday != null) {
      // Move forward to the next matching weekday (today counts if the time
      // is still ahead).
      while (next.weekday != weekday || !next.isAfter(now)) {
        next = next.add(const Duration(days: 1));
      }
      return next;
    }
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    return next;
  }
}

/// Runs [action] and logs failures instead of crashing; reminders are a
/// helpful extra and must never break the app.
Future<void> runReminderTask(Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    debugPrint('Reminders were not updated: $error');
  }
}
