import '../../core/time/date_key.dart';

/// Persisted user settings.
class AppSettings {
  const AppSettings({
    this.weekStartDay = WeekStartDay.saturday,
    this.defaultSnoozeMinutes = 15,
    this.defaultNagIntervalMinutes = 15,
    this.defaultNagMaxRepeats = 6,
    this.overdueGraceMinutes = 60,
    this.onboardingCompleted = false,
    this.hiosChecklistMask = 0,
    this.lastBackupAtMs,
    this.lastBackupChecksum,
    this.lastBackupFileName,
    this.localeCode = 'en',
    this.themeMode = 'light',
    this.hideOnLockScreen = false,
  });

  final WeekStartDay weekStartDay;
  final int defaultSnoozeMinutes;
  final int defaultNagIntervalMinutes;
  final int defaultNagMaxRepeats;
  final int overdueGraceMinutes;
  final bool onboardingCompleted;
  final int hiosChecklistMask;
  final int? lastBackupAtMs;
  final String? lastBackupChecksum;
  final String? lastBackupFileName;
  final String localeCode;
  final String themeMode;
  final bool hideOnLockScreen;

  bool get isDarkMode => themeMode == 'dark';

  AppSettings copyWith({
    WeekStartDay? weekStartDay,
    int? defaultSnoozeMinutes,
    int? defaultNagIntervalMinutes,
    int? defaultNagMaxRepeats,
    int? overdueGraceMinutes,
    bool? onboardingCompleted,
    int? hiosChecklistMask,
    int? lastBackupAtMs,
    String? lastBackupChecksum,
    String? lastBackupFileName,
    String? localeCode,
    String? themeMode,
    bool? hideOnLockScreen,
  }) {
    return AppSettings(
      weekStartDay: weekStartDay ?? this.weekStartDay,
      defaultSnoozeMinutes: defaultSnoozeMinutes ?? this.defaultSnoozeMinutes,
      defaultNagIntervalMinutes:
          defaultNagIntervalMinutes ?? this.defaultNagIntervalMinutes,
      defaultNagMaxRepeats: defaultNagMaxRepeats ?? this.defaultNagMaxRepeats,
      overdueGraceMinutes: overdueGraceMinutes ?? this.overdueGraceMinutes,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      hiosChecklistMask: hiosChecklistMask ?? this.hiosChecklistMask,
      lastBackupAtMs: lastBackupAtMs ?? this.lastBackupAtMs,
      lastBackupChecksum: lastBackupChecksum ?? this.lastBackupChecksum,
      lastBackupFileName: lastBackupFileName ?? this.lastBackupFileName,
      localeCode: localeCode ?? this.localeCode,
      themeMode: themeMode ?? this.themeMode,
      hideOnLockScreen: hideOnLockScreen ?? this.hideOnLockScreen,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'weekStartDay': weekStartDay.toStorage(),
        'defaultSnoozeMinutes': defaultSnoozeMinutes,
        'defaultNagIntervalMinutes': defaultNagIntervalMinutes,
        'defaultNagMaxRepeats': defaultNagMaxRepeats,
        'overdueGraceMinutes': overdueGraceMinutes,
        'onboardingCompleted': onboardingCompleted,
        'hiosChecklistMask': hiosChecklistMask,
        'lastBackupAtMs': lastBackupAtMs,
        'lastBackupChecksum': lastBackupChecksum,
        'lastBackupFileName': lastBackupFileName,
        'localeCode': localeCode,
        'themeMode': themeMode,
        'hideOnLockScreen': hideOnLockScreen,
      };

  factory AppSettings.fromJson(Map<String, Object?> json) => AppSettings(
        weekStartDay: WeekStartDay.fromStorage(json['weekStartDay']?.toString()),
        defaultSnoozeMinutes:
            ((json['defaultSnoozeMinutes'] as num?)?.toInt() ?? 15).clamp(5, 120),
        defaultNagIntervalMinutes:
            ((json['defaultNagIntervalMinutes'] as num?)?.toInt() ?? 15)
                .clamp(5, 120),
        defaultNagMaxRepeats:
            ((json['defaultNagMaxRepeats'] as num?)?.toInt() ?? 6).clamp(0, 12),
        overdueGraceMinutes:
            ((json['overdueGraceMinutes'] as num?)?.toInt() ?? 60).clamp(15, 240),
        onboardingCompleted: json['onboardingCompleted'] == true ||
            json['onboardingCompleted'] == 1,
        hiosChecklistMask: (json['hiosChecklistMask'] as num?)?.toInt() ?? 0,
        lastBackupAtMs: (json['lastBackupAtMs'] as num?)?.toInt(),
        lastBackupChecksum: json['lastBackupChecksum'] as String?,
        lastBackupFileName: json['lastBackupFileName'] as String?,
        localeCode: json['localeCode']?.toString() == 'bn' ? 'bn' : 'en',
        themeMode: json['themeMode']?.toString() == 'dark' ? 'dark' : 'light',
        hideOnLockScreen: json['hideOnLockScreen'] == true ||
            json['hideOnLockScreen'] == 1,
      );
}
