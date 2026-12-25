import 'native_bridge.dart';

/// Pure-Kotlin notification permission & test feedback bridge (zero plugin or tz_data overhead).
///
/// Actual alarm firing, nag chains, full-screen lock-screen wake, and instant action buttons
/// are orchestrated via [AlarmCoordinator] + native Kotlin `AlarmScheduler` so
/// notification clicks respond instantaneously on low-RAM Android devices.
class NotificationService {
  NotificationService({
    this.bridge = const MethodChannelNativeBridge(),
  });

  final NativeBridge bridge;
  bool _initialized = false;

  Future<void> init() async {
    _initialized = true;
  }

  Future<void> requestPermissions() async {
    try {
      await bridge.requestNotificationPermission();
    } on Object {
      // Safe fallback on unsupported hosts / API < 33.
    }
  }

  Future<void> showQuickFeedback({
    required String title,
    required String body,
  }) async {
    try {
      if (!_initialized) await init();
      await bridge.sendTestNotification();
    } on Object {
      // Ignore if test host.
    }
  }
}

/// Zero-I/O fake notification service for instant deterministic unit & widget tests.
class NoopNotificationService extends NotificationService {
  NoopNotificationService() : super(bridge: NoopNativeBridge());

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
