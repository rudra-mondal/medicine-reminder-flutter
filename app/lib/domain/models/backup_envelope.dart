import 'dart:typed_data';
import 'app_settings.dart';
import 'day_override.dart';
import 'dose_log.dart';
import 'medicine.dart';

/// Complete versioned `.medr` offline backup envelope with per-entry SHA-256 verification.
class BackupEnvelope {
  const BackupEnvelope({
    required this.format,
    required this.schemaVersion,
    required this.appVersion,
    required this.exportedAtMs,
    required this.dataSha256,
    required this.photoSha256s,
    required this.payload,
  });

  static const String currentFormat = 'com.mondallabs.medicinereminder.medr';
  static const int currentSchemaVersion = 2;
  static const String fileExtension = '.medr';

  final String format;
  final int schemaVersion;
  final String appVersion;
  final int exportedAtMs;
  final String dataSha256;
  final Map<String, String> photoSha256s;
  final BackupPayload payload;
}

class BackupPayload {
  const BackupPayload({
    required this.medicines,
    required this.overrides,
    required this.doseLogs,
    required this.settings,
    this.photosBytes = const <String, Uint8List>{},
  });

  final List<Medicine> medicines;
  final List<DayOverride> overrides;
  final List<DoseLog> doseLogs;
  final AppSettings settings;

  /// Raw binary thumbnail map (`med_<uuid>.jpg` -> bytes). Never base64-encoded!
  final Map<String, Uint8List> photosBytes;

  /// Structured `data.json` payload (strictly zero embedded photo bytes).
  Map<String, Object?> toDataJson() => <String, Object?>{
        'medicines': medicines.map((m) => m.toJson()).toList(),
        'overrides': overrides.map((o) => o.toJson()).toList(),
        'doseLogs': doseLogs.map((l) => l.toJson()).toList(),
        'settings': settings.toJson(),
      };
}
