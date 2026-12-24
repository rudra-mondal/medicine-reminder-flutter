import 'package:home_widget/home_widget.dart';
import 'native_bridge.dart';

/// Writes the canonical widget snapshot through `home_widget` SharedPreferences
/// AND triggers all 4 native XML AppWidgetProviders to redraw immediately.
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
    try {
      await HomeWidget.saveWidgetData<String>(snapshotKey, snapshotJson);
    } on Object {
      // Fallback handled right below via MethodChannel.
    }
    await _bridge.refreshWidgets(snapshotJson);
    for (final name in providerNames) {
      try {
        await HomeWidget.updateWidget(
          qualifiedAndroidName: 'com.mondallabs.medicinereminder.widgets.$name',
        );
      } on Object {
        // Ignore in tests or if widget isn't placed.
      }
    }
  }
}
