import 'dart:convert';
import 'package:flutter/services.dart';
import '../domain/models/pending_action.dart';

class SystemHealthStatus {
  const SystemHealthStatus({
    required this.notificationsEnabled,
    required this.exactAlarmAllowed,
    required this.batteryUnrestricted,
    this.fullScreenIntentAllowed = true,
    required this.manufacturer,
    required this.model,
    required this.sdkInt,
  });

  final bool notificationsEnabled;
  final bool exactAlarmAllowed;
  final bool batteryUnrestricted;
  final bool fullScreenIntentAllowed;
  final String manufacturer;
  final String model;
  final int sdkInt;

  bool get isTecnoOrTranssion {
    final m = manufacturer.toLowerCase();
    return m.contains('tecno') || m.contains('infinix') || m.contains('itel');
  }

  static const fallback = SystemHealthStatus(
    notificationsEnabled: true,
    exactAlarmAllowed: true,
    batteryUnrestricted: true,
    fullScreenIntentAllowed: true,
    manufacturer: 'Android',
    model: 'Device',
    sdkInt: 31,
  );
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.versionName,
    required this.buildNumber,
  });

  final String versionName;
  final String buildNumber;

  static const fallback = AppVersionInfo(versionName: '1.0.0', buildNumber: '1');
}

/// Thin MethodChannel wrapper over native Android Kotlin alarm, MediaStore & OEM helpers.
abstract class NativeBridge {
  Future<AppVersionInfo> getAppVersion();
  Future<void> syncAlarms({
    required String alarmsJson,
    required int midnightAtMs,
  });

  Future<void> cancelDoseAlarms({
    required String medicineId,
    required String dateIso,
    required String timeIso,
    required List<int> ids,
  });

  Future<void> cancelMedicineAlarms(String medicineId);

  Future<void> refreshWidgets(String snapshotJson);

  Future<List<PendingNativeAction>> getPendingNativeActions();

  Future<void> ackPendingNativeActions(List<String> actionIds);

  Future<void> clearPendingNativeActions();

  Future<String?> consumeInitialTab();

  void setOpenTabHandler(void Function(String tab)? handler);

  Future<String?> saveDocumentFile({
    required String subfolder,
    required String filename,
    required String content,
    required String mimeType,
  });

  Future<String?> saveDocumentBytes({
    required String subfolder,
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  });

  Future<bool> sendTestNotification();

  Future<bool> requestNotificationPermission();

  Future<void> previewFullScreenAlarm({int snoozeMinutes = 15});

  Future<SystemHealthStatus> checkSystemHealth();

  Future<bool> openSystemSetting(String target);

  Future<bool> openExternalUrl(String url);
}

class MethodChannelNativeBridge implements NativeBridge {
  const MethodChannelNativeBridge();

  static const MethodChannel _channel =
      MethodChannel('com.mondallabs.medicinereminder/native');

  @override
  Future<AppVersionInfo> getAppVersion() async {
    try {
      final res = await _channel.invokeMapMethod<String, Object?>('getAppVersion');
      if (res == null) return AppVersionInfo.fallback;
      final v = res['versionName']?.toString() ?? '1.0.0';
      final b = res['buildNumber']?.toString() ?? '1';
      return AppVersionInfo(versionName: v, buildNumber: b);
    } on Object {
      return AppVersionInfo.fallback;
    }
  }

  @override
  Future<void> syncAlarms({
    required String alarmsJson,
    required int midnightAtMs,
  }) async {
    try {
      await _channel.invokeMethod<bool>('syncAlarms', <String, Object?>{
        'alarmsJson': alarmsJson,
        'midnightAtMs': midnightAtMs,
      });
    } on PlatformException {
      // Non-Android / test environment safe degradation.
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }

  @override
  Future<void> cancelDoseAlarms({
    required String medicineId,
    required String dateIso,
    required String timeIso,
    required List<int> ids,
  }) async {
    try {
      await _channel.invokeMethod<bool>('cancelDoseAlarms', <String, Object?>{
        'medicineId': medicineId,
        'dateIso': dateIso,
        'timeIso': timeIso,
        'ids': ids,
      });
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  @override
  Future<void> cancelMedicineAlarms(String medicineId) async {
    if (medicineId.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>(
        'cancelMedicineAlarms',
        <String, Object?>{'medicineId': medicineId},
      );
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  @override
  Future<void> refreshWidgets(String snapshotJson) async {
    try {
      await _channel.invokeMethod<bool>('refreshWidgets', <String, Object?>{
        'snapshotJson': snapshotJson,
      });
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  @override
  Future<List<PendingNativeAction>> getPendingNativeActions() async {
    try {
      final raw = await _channel.invokeMethod<String>('getPendingNativeActions');
      if (raw == null || raw.isEmpty) return const <PendingNativeAction>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <PendingNativeAction>[];
      return decoded
          .map(PendingNativeAction.tryFromJson)
          .whereType<PendingNativeAction>()
          .toList();
    } on Object {
      return const <PendingNativeAction>[];
    }
  }

  @override
  Future<void> ackPendingNativeActions(List<String> actionIds) async {
    if (actionIds.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>(
        'ackPendingNativeActions',
        <String, Object?>{'actionIds': actionIds},
      );
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  @override
  Future<void> clearPendingNativeActions() async {
    try {
      await _channel.invokeMethod<bool>('clearPendingNativeActions');
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  @override
  Future<String?> consumeInitialTab() async {
    try {
      return await _channel.invokeMethod<String>('consumeInitialTab');
    } on Object {
      return null;
    }
  }

  @override
  void setOpenTabHandler(void Function(String tab)? handler) {
    if (handler == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openTab') {
        final tab = call.arguments?.toString();
        if (tab != null && tab.isNotEmpty) handler(tab);
      }
    });
  }

  @override
  Future<String?> saveDocumentFile({
    required String subfolder,
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    try {
      return await _channel.invokeMethod<String>(
        'saveDocumentFile',
        <String, Object?>{
          'subfolder': subfolder,
          'filename': filename,
          'content': content,
          'mimeType': mimeType,
        },
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<String?> saveDocumentBytes({
    required String subfolder,
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    try {
      return await _channel.invokeMethod<String>(
        'saveDocumentBytes',
        <String, Object?>{
          'subfolder': subfolder,
          'filename': filename,
          'bytes': bytes,
          'mimeType': mimeType,
        },
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<bool> sendTestNotification() async {
    try {
      return await _channel.invokeMethod<bool>('sendTestNotification') == true;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestNotificationPermission') ==
          true;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> previewFullScreenAlarm({int snoozeMinutes = 15}) async {
    try {
      await _channel.invokeMethod<bool>(
        'previewFullScreenAlarm',
        <String, Object?>{'snoozeMinutes': snoozeMinutes},
      );
    } on Object {
      // Ignore.
    }
  }

  @override
  Future<SystemHealthStatus> checkSystemHealth() async {
    try {
      final res = await _channel.invokeMapMethod<String, Object?>(
        'checkSystemHealth',
      );
      if (res == null) return SystemHealthStatus.fallback;
      return SystemHealthStatus(
        notificationsEnabled: res['notificationsEnabled'] == true,
        exactAlarmAllowed: res['exactAlarmAllowed'] == true,
        batteryUnrestricted: res['batteryUnrestricted'] == true,
        fullScreenIntentAllowed: res['fullScreenIntentAllowed'] != false,
        manufacturer: res['manufacturer']?.toString() ?? 'Android',
        model: res['model']?.toString() ?? 'Device',
        sdkInt: (res['sdkInt'] as num?)?.toInt() ?? 31,
      );
    } on Object {
      return SystemHealthStatus.fallback;
    }
  }

  @override
  Future<bool> openSystemSetting(String target) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openSystemSetting',
        <String, Object?>{'target': target},
      );
      return ok == true;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> openExternalUrl(String url) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openExternalUrl',
        <String, Object?>{'url': url},
      );
      return ok == true;
    } on Object {
      return false;
    }
  }
}

/// No-op fake bridge for deterministic unit & widget tests.
class NoopNativeBridge implements NativeBridge {
  NoopNativeBridge();

  final List<String> savedDocuments = <String>[];
  final Map<String, Uint8List> savedBinaryDocuments = <String, Uint8List>{};
  String? lastSnapshotJson;
  String? lastAlarmsJson;
  List<PendingNativeAction> queuedActions = <PendingNativeAction>[];
  final List<String> ackedIds = <String>[];

  @override
  Future<AppVersionInfo> getAppVersion() async =>
      const AppVersionInfo(versionName: '1.0.0', buildNumber: '1');

  @override
  Future<void> ackPendingNativeActions(List<String> actionIds) async {
    ackedIds.addAll(actionIds);
    queuedActions.removeWhere((a) => actionIds.contains(a.actionId));
  }

  @override
  Future<void> cancelDoseAlarms({
    required String medicineId,
    required String dateIso,
    required String timeIso,
    required List<int> ids,
  }) async {}

  @override
  Future<void> cancelMedicineAlarms(String medicineId) async {
    cancelledMedicineIds.add(medicineId);
  }

  @override
  Future<void> clearPendingNativeActions() async {
    queuedActions.clear();
  }

  @override
  Future<String?> consumeInitialTab() async {
    final t = pendingInitialTab;
    pendingInitialTab = null;
    return t;
  }

  @override
  void setOpenTabHandler(void Function(String tab)? handler) {
    openTabHandler = handler;
  }

  final List<String> cancelledMedicineIds = <String>[];
  String? pendingInitialTab;
  void Function(String tab)? openTabHandler;

  @override
  Future<SystemHealthStatus> checkSystemHealth() async =>
      SystemHealthStatus.fallback;

  @override
  Future<List<PendingNativeAction>> getPendingNativeActions() async =>
      List<PendingNativeAction>.of(queuedActions);

  @override
  Future<bool> openSystemSetting(String target) async => true;

  final List<String> openedUrls = <String>[];

  @override
  Future<bool> openExternalUrl(String url) async {
    openedUrls.add(url);
    return true;
  }

  @override
  Future<void> previewFullScreenAlarm({int snoozeMinutes = 15}) async {}

  @override
  Future<void> refreshWidgets(String snapshotJson) async {
    lastSnapshotJson = snapshotJson;
  }

  @override
  Future<String?> saveDocumentFile({
    required String subfolder,
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    savedDocuments.add('$subfolder/$filename');
    return 'Documents/$subfolder/$filename';
  }

  @override
  Future<String?> saveDocumentBytes({
    required String subfolder,
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final key = '$subfolder/$filename';
    savedDocuments.add(key);
    savedBinaryDocuments[key] = bytes;
    return 'Documents/$key';
  }

  @override
  Future<bool> sendTestNotification() async => true;

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<void> syncAlarms({
    required String alarmsJson,
    required int midnightAtMs,
  }) async {
    lastAlarmsJson = alarmsJson;
  }
}
