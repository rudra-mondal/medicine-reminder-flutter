import 'app_settings.dart';
import 'day_override.dart';
import 'dose_log.dart';
import 'medicine.dart';

/// Complete versioned offline backup envelope with SHA-256 integrity checksum.
class BackupEnvelope {
  const BackupEnvelope({
    required this.format,
    required this.schemaVersion,
    required this.exportedAtMs,
    required this.sha256,
    required this.payload,
  });

  static const String currentFormat =
      'com.mondallabs.medicinereminder.backup';
  static const int currentSchemaVersion = 1;

  final String format;
  final int schemaVersion;
  final int exportedAtMs;
  final String sha256;
  final BackupPayload payload;
}

class BackupPayload {
  const BackupPayload({
    required this.medicines,
    required this.overrides,
    required this.doseLogs,
    required this.settings,
    this.photosBase64 = const <String, String>{},
  });

  final List<Medicine> medicines;
  final List<DayOverride> overrides;
  final List<DoseLog> doseLogs;
  final AppSettings settings;

  /// Map of safe validated photo filename -> base64 JPEG/PNG bytes.
  final Map<String, String> photosBase64;

  Map<String, Object?> toCanonicalJson() => <String, Object?>{
        'medicines': medicines.map((m) => m.toJson()).toList(),
        'overrides': overrides.map((o) => o.toJson()).toList(),
        'doseLogs': doseLogs.map((l) => l.toJson()).toList(),
        'settings': settings.toJson(),
        'photosBase64': photosBase64,
      };
}
