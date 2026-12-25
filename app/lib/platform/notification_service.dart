import 'dart:ui' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import '../core/ids/notification_id.dart';

/// Initializes `flutter_local_notifications` and Android permission prompts.
///
/// Actual alarm firing / nag / full-screen lock-screen wake / instant action buttons
/// are orchestrated via [AlarmCoordinator] + native Kotlin `AlarmScheduler` so
/// notification clicks respond instantaneously on Tecno Pop 7's 2 GB RAM.
class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      const androidSettings =
          AndroidInitializationSettings('@drawable/ic_stat_pill');
      const settings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(settings: settings);
      _initialized = true;
    } on Object {
      // Safe fallback in headless tests / non-Android hosts.
    }
  }

  Future<void> requestPermissions() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } on Object {
      // Ignore on unsupported hosts / API < 33.
    }
  }

  Future<void> showQuickFeedback({
    required String title,
    required String body,
  }) async {
    try {
      if (!_initialized) await init();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'med_standard',
          'Medicine Reminders',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_stat_pill',
          color: Color(0xFF0F213B),
          largeIcon: DrawableResourceAndroidBitmap('ic_notif_brand'),
        ),
      );
      await _plugin.show(
        id: NotificationIdAllocator.testNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } on Object {
      // Ignore if test host.
    }
  }
}

/// Zero-I/O fake notification service for instant deterministic unit & widget tests.
class NoopNotificationService extends NotificationService {
  NoopNotificationService();

  @override
  Future<void> init() async {}

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> showQuickFeedback({
    required String title,
    required String body,
  }) async {}
}
