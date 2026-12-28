import 'native_bridge.dart';

/// Writes the canonical widget snapshot through the locked native MethodChannel path
/// (eliminating the lockless `HomeWidget.saveWidgetData` TOCTOU race and 5x redundant redraws).
class WidgetSyncService {
  const WidgetSyncService(this._bridge);

  final NativeBridge _bridge;
  static const String snapshotKey = 'mr_widget_snapshot_json';

  static const List<String> providerNames = <String>[
    'StatusBadgeWidgetProvider',
    'TodayStatusWidgetProvider',
    'TodayTomorrowWidgetProvider',
    'WeeklyStripWidgetProvider',
  ];

  Future<void> syncSnapshot(String snapshotJson) async {
    await _bridge.refreshWidgets(snapshotJson);
  }
}
