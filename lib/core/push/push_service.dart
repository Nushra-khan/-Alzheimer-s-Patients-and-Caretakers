import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Phone settings that decide whether alerts reach the caregiver.
@immutable
class AlertDeliveryStatus {
  const AlertDeliveryStatus({
    required this.configured,
    required this.registered,
    required this.notificationsEnabled,
    required this.dndAccess,
    required this.emergencyBypassesDnd,
    required this.ignoringBatteryOptimizations,
  });

  const AlertDeliveryStatus.unknown()
    : configured = false,
      registered = false,
      notificationsEnabled = false,
      dndAccess = false,
      emergencyBypassesDnd = false,
      ignoringBatteryOptimizations = false;

  /// The app was built with Firebase settings.
  final bool configured;

  /// This phone's push token was saved for the signed-in caregiver.
  final bool registered;
  final bool notificationsEnabled;
  final bool dndAccess;
  final bool emergencyBypassesDnd;
  final bool ignoringBatteryOptimizations;

  bool get ready => configured && registered && notificationsEnabled;
}

/// Caregiver push notifications through Firebase Cloud Messaging.
///
/// After a caregiver signs in, [start] asks for notification permission,
/// saves this phone's token in Supabase and keeps it up to date. Alerts are
/// sent by the send-notifications Edge Function. When the app is closed or
/// in the background Android shows them itself, on the channels created in
/// AlertChannels.kt. While the app is open, they are shown here.
class PushService {
  PushService._();

  static final instance = PushService._();

  static const _settings = MethodChannel('memora/alert_settings');

  /// Increments when the caregiver taps an alert notification, so the
  /// caregiver screens can open the Alerts tab.
  final openAlertsRequests = ValueNotifier<int>(0);
  int _handledOpenRequests = 0;

  /// True once for each tap that has not been acted on yet.
  bool takeOpenAlertsRequest() {
    if (openAlertsRequests.value == _handledOpenRequests) return false;
    _handledOpenRequests = openAlertsRequests.value;
    return true;
  }

  final _local = FlutterLocalNotificationsPlugin();
  Future<bool>? _firebaseReady;
  bool _localReady = false;
  String? _token;
  SupabaseClient? _client;
  StreamSubscription<String>? _tokenRefresh;
  StreamSubscription<RemoteMessage>? _foreground;
  StreamSubscription<RemoteMessage>? _opened;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> _initFirebase() async {
    if (!isSupported || !AppConfig.hasFirebaseConfiguration) return false;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: AppConfig.firebaseApiKey,
            appId: AppConfig.firebaseAppId,
            messagingSenderId: AppConfig.firebaseMessagingSenderId,
            projectId: AppConfig.firebaseProjectId,
          ),
        );
      }
      return true;
    } catch (error) {
      debugPrint('Firebase could not start: $error');
      return false;
    }
  }

  Future<void> _initLocal() async {
    if (_localReady) return;
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == 'alert') openAlertsRequests.value++;
      },
    );
    _localReady = true;
  }

  /// Registers this phone for the signed-in caregiver. Safe to call more
  /// than once; failures are logged and never break the app.
  Future<void> start(SupabaseClient client) async {
    if (!await (_firebaseReady ??= _initFirebase())) return;
    _client = client;
    try {
      await _initLocal();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      // Recreates the emergency channel with Do Not Disturb bypass if the
      // caregiver granted that since the app started.
      await _settings.invokeMethod<bool>('refreshChannels');

      // getToken/onTokenRefresh/deleteToken are deprecated in favour of
      // register()/onRegistered, which return a Firebase Installation ID.
      // The server sends with FCM v1 `message.token`, which needs this token.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null) await _register(token);

      // ignore: deprecated_member_use
      _tokenRefresh ??= messaging.onTokenRefresh.listen(_register);
      _foreground ??= FirebaseMessaging.onMessage.listen(_showWhileOpen);
      _opened ??= FirebaseMessaging.onMessageOpenedApp.listen(_handleOpened);

      final initial = await messaging.getInitialMessage();
      if (initial != null) _handleOpened(initial);
    } catch (error) {
      debugPrint('Push notifications were not set up: $error');
    }
  }

  Future<void> _register(String token) async {
    final client = _client;
    if (client == null || client.auth.currentUser == null) return;
    try {
      await client.rpc(
        'register_push_token',
        params: {'target_token': token, 'target_platform': 'android'},
      );
      _token = token;
    } catch (error) {
      debugPrint('Push token was not saved: $error');
    }
  }

  /// Stops alerts on this phone. Call before signing out, while the session
  /// is still valid, so the next person to use the phone gets nothing.
  Future<void> stop() async {
    final token = _token;
    final client = _client;
    _token = null;
    await _tokenRefresh?.cancel();
    await _foreground?.cancel();
    await _opened?.cancel();
    _tokenRefresh = _foreground = _opened = null;
    if (token == null || client == null) return;
    try {
      // Do not hold up signing out when the phone is offline.
      await client
          .rpc('unregister_push_token', params: {'target_token': token})
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      debugPrint('Push token was not removed: $error');
    }
    try {
      // A new token is created next time someone signs in, so even if the
      // server call above failed, the old token stops working.
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}
  }

  void _handleOpened(RemoteMessage message) {
    if (message.data['alert_id'] != null) openAlertsRequests.value++;
  }

  /// Android does not show push notifications while the app is in front,
  /// so show them here on the same channel (same sound and priority).
  Future<void> _showWhileOpen(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    final channel = notification.android?.channelId ?? 'memora_care_alerts';
    final emergency = channel == 'memora_emergency_alerts';
    await _initLocal();
    await _local.show(
      id: (message.data['alert_id'] ?? message.messageId ?? '').hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          emergency ? 'Emergency alerts' : 'Care alerts',
          importance: Importance.max,
          priority: Priority.max,
          category: emergency
              ? AndroidNotificationCategory.alarm
              : AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
        ),
      ),
      payload: message.data['alert_id'] != null ? 'alert' : null,
    );
  }

  /// Current phone settings for the Notifications card.
  Future<AlertDeliveryStatus> status() async {
    if (!isSupported) return const AlertDeliveryStatus.unknown();
    try {
      final values = await _settings.invokeMapMethod<String, bool>('status');
      return AlertDeliveryStatus(
        configured: AppConfig.hasFirebaseConfiguration,
        registered: _token != null,
        notificationsEnabled: values?['notificationsEnabled'] ?? false,
        dndAccess: values?['dndAccess'] ?? false,
        emergencyBypassesDnd: values?['emergencyBypassesDnd'] ?? false,
        ignoringBatteryOptimizations:
            values?['ignoringBatteryOptimizations'] ?? false,
      );
    } catch (_) {
      return const AlertDeliveryStatus.unknown();
    }
  }

  Future<void> openDndAccess() => _settings.invokeMethod('openDndAccess');

  Future<void> openEmergencyChannel() =>
      _settings.invokeMethod('openEmergencyChannel');

  Future<void> openBatterySettings() =>
      _settings.invokeMethod('openBatterySettings');

  /// Asks the server to send a test notification to this caregiver's
  /// phones. Returns an error message, or null when it was sent.
  Future<String?> sendTest() async {
    final client = _client;
    if (client == null) return 'Push notifications are not set up yet.';
    try {
      await client.functions.invoke('send-notifications', body: {'test': true});
      return null;
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map && details['error'] is String) {
        return details['error'] as String;
      }
      return 'The test alert could not be sent (${error.status}).';
    } catch (error) {
      return 'The test alert could not be sent. Check the internet connection.';
    }
  }
}
