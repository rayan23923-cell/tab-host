import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;
import 'package:flutter/foundation.dart';
import 'dart:async';
import '../platform/platform.dart';
import '../models/follow_up.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static bool _initialized = false;
  
  static final StreamController<String?> _onNotificationTapStream = StreamController<String?>.broadcast();
  static Stream<String?> get onNotificationTap => _onNotificationTapStream.stream;

  static Future<void> initialize() async {
    if (_initialized) return;

    try {
      // Initialize timezone
      tz.initializeTimeZones();
    } catch (e) {
      debugPrint('Timezone init error: $e');
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    
    // Windows & Linux settings
    final linuxSettings = LinuxInitializationSettings(defaultActionName: 'Open notification');
    
    // Attempt to handle Windows integration safely
    // Note: Windows notification icon must be added to windows/runner/resources if strict
    // but default often works or falls back.
    
    final initSettings = InitializationSettings(
      android: androidSettings,
      linux: linuxSettings,
      // macOS: const DarwinInitializationSettings(), // Uncomment if macOS needed
    );

    try {
      await _notifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationTap,
      );

      // Initialize FCM
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await _setupFCM();
      }

      _initialized = true;
    } catch (e) {
      debugPrint('Notification Plugin Init Error: $e');
    }
  }

  static Future<void> _setupFCM() async {
    try {
      // 1. Request Permission
      NotificationSettings settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        provisional: false,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        debugPrint('User granted notification permission');
        
        // 2. Subscribe to Update Topic
        final platform = Platform.isAndroid ? 'android' : 'ios';
        await _messaging.subscribeToTopic('app_updates');
        await _messaging.subscribeToTopic('app_updates_$platform');
        
        // 3. Configure Foreground Messaging
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          debugPrint('FCM Foreground: ${message.notification?.title}');
          if (message.notification != null) {
            showLocalNotification(
              id: message.hashCode,
              title: message.notification!.title ?? 'App Update',
              body: message.notification!.body ?? 'A new version is available!',
            );
          }
        });
      }
    } catch (e) {
      debugPrint('FCM Setup Error: $e');
    }
  }

  static void _onNotificationTap(NotificationResponse response) {
    // Handle notification tap - add payload to stream
    if (response.payload != null) {
      _onNotificationTapStream.add(response.payload);
    }
  }

  /// Schedule notifications for a follow-up
  /// Creates 2 notifications: 1 day before and 1 hour before
  static Future<void> scheduleFollowUpNotification(
    FollowUp followUp,
    String patientName,
    String patientId,
  ) async {
    if (!_initialized) await initialize();

    final scheduledDate = followUp.scheduledDate;
    final now = DateTime.now();

    // Don't schedule if the follow-up is in the past
    if (scheduledDate.isBefore(now)) return;

    // Notification 1 day before
    final oneDayBefore = scheduledDate.subtract(const Duration(days: 1));
    if (oneDayBefore.isAfter(now)) {
      await _scheduleNotification(
        id: followUp.id.hashCode,
        title: 'Follow-up Reminder',
        body: 'Tomorrow: ${followUp.title} for $patientName',
        scheduledDate: oneDayBefore,
        payload: patientId,
      );
    }

    // Notification 1 hour before
    final oneHourBefore = scheduledDate.subtract(const Duration(hours: 1));
    if (oneHourBefore.isAfter(now)) {
      await _scheduleNotification(
        id: followUp.id.hashCode + 1, // Different ID for second notification
        title: 'Follow-up Soon',
        body: 'In 1 hour: ${followUp.title} for $patientName',
        scheduledDate: oneHourBefore,
        payload: patientId,
      );
    }
  }

  static Future<void> _scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    String? payload,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      'follow_up_channel',
      'Follow-up Reminders',
      channelDescription: 'Notifications for upcoming patient follow-ups',
      importance: Importance.high,
      priority: Priority.high,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    await _notifications.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(scheduledDate, tz.local),
      notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );
  }

  /// Cancel notifications for a specific follow-up
  static Future<void> cancelFollowUpNotification(String followUpId) async {
    final id = followUpId.hashCode;
    await _notifications.cancel(id);
    await _notifications.cancel(id + 1); // Cancel both notifications
  }

  /// Cancel all notifications
  static Future<void> cancelAllNotifications() async {
    await _notifications.cancelAll();
  }

  /// Schedule notifications for an appointment
  static Future<void> scheduleAppointmentNotification(
    String patientName,
    DateTime scheduledDate,
    String patientId,
  ) async {
    if (!_initialized) await initialize();

    final now = DateTime.now();
    if (scheduledDate.isBefore(now)) return;

    // Notification 2 hours before
    final twoHoursBefore = scheduledDate.subtract(const Duration(hours: 2));
    if (twoHoursBefore.isAfter(now)) {
      await _scheduleNotification(
        id: patientId.hashCode + 1000,
        title: 'Upcoming Appointment',
        body: 'Appointment with $patientName in 2 hours',
        scheduledDate: twoHoursBefore,
        payload: patientId,
      );
    }
  }

  /// Request notification permissions (Android 13+)
  static Future<bool> requestPermissions() async {
    if (!_initialized) await initialize();

    final androidImplementation = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidImplementation != null) {
      final granted = await androidImplementation.requestNotificationsPermission();
      return granted ?? false;
    }

    return true;
  }

  /// A new staff message (see `MessageProvider`) — its own channel, separate from
  /// [showLocalNotification]'s `alert_channel`, so a future settings screen could let staff mute
  /// one without the other. `Importance.max` on Android plays the channel's default sound and
  /// shows a heads-up banner automatically; this is this app's only notification path that isn't
  /// gated on real internet access (no FCM involved — see `RealtimeService`), since it fires from
  /// a message the LAN WebSocket already delivered.
  ///
  /// `channelShowBadge`/`number` are what put the small unread-count badge on the launcher icon
  /// (Android draws this itself from active notifications — no extra plugin needed): each
  /// message posts as its own notification with `number: 1`, so a launcher that sums those
  /// (Samsung, Xiaomi, ...) shows the true count of *still-active* (unread) message
  /// notifications, and a launcher that only shows a dot (stock/Pixel) still shows one. That
  /// only stays accurate if something cancels the notification once the message is actually
  /// read — see [cancelNotification], called from `MessageProvider` on read/on opening the
  /// Messages screen.
  static Future<void> showMessageNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) await initialize();

    const androidDetails = AndroidNotificationDetails(
      'messages_channel',
      'Staff Messages',
      channelDescription: 'New messages from other staff members',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
      channelShowBadge: true,
      autoCancel: true,
      number: 1,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    await _notifications.show(id, title, body, notificationDetails, payload: payload);
  }

  /// A case shared with this device's doctor by another staff member — own channel (separate from
  /// [showMessageNotification]'s), same LAN-only realtime path (no FCM/internet involved): fired
  /// straight off the `case_shared` WebSocket event, see `PatientProvider`'s realtime listener.
  static Future<void> showCaseSharedNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) await initialize();

    const androidDetails = AndroidNotificationDetails(
      'case_shared_channel',
      'Shared Cases',
      channelDescription: 'A colleague shared a patient case with you',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    await _notifications.show(id, title, body, notificationDetails, payload: payload);
  }

  /// Dismisses one still-showing notification — removes it from the notification panel and,
  /// since it's no longer "active", drops it out of whatever badge count the launcher is summing
  /// (see [showMessageNotification]'s doc comment). Safe to call for an id that was already
  /// dismissed (by the user, or by tapping it) — `cancel` on an unknown id is a no-op.
  static Future<void> cancelNotification(int id) async {
    await _notifications.cancel(id);
  }

  /// Show a simple local notification immediately
  static Future<void> showLocalNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) await initialize();

    const androidDetails = AndroidNotificationDetails(
      'alert_channel',
      'System Alerts',
      channelDescription: 'Notifications for new requests and results',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    await _notifications.show(
      id,
      title,
      body,
      notificationDetails,
      payload: payload,
    );
  }
}
