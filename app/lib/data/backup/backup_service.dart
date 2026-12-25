import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../core/result/app_result.dart';
import '../../core/security/input_validator.dart';
import '../../core/security/path_guard.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/backup_envelope.dart';
import '../../domain/models/day_override.dart';
import '../../domain/models/dose_log.dart';
import '../../domain/models/medicine.dart';
import '../../domain/repositories/medicine_repository.dart';
import '../media/photo_store.dart';

/// Versioned, SHA-256 checksum-verified offline backup & non-destructive restore engine.
class BackupService {
  const BackupService({
    required this.repository,
    this.photoStore,
  });

  final MedicineRepository repository;
  final PhotoStore? photoStore;

  /// Builds a signed (SHA-256 checksum) canonical JSON backup string.
  Future<(String json, BackupEnvelope envelope)> createBackupJson({
    required int exportedAtMs,
  }) async {
    final medicines = await repository.getMedicines(includeDeleted: true);
    final overrides = await repository.getAllOverrides();
    final logs = await repository.getAllLogs();
    final settings = await repository.getSettings();
    final photos = photoStore == null
        ? const <String, String>{}
        : await photoStore!.exportReferencedPhotosBase64(
            medicines.map((m) => m.photoRelPath),
          );

    final payload = BackupPayload(
      medicines: medicines,
      overrides: overrides,
      doseLogs: logs,
      settings: settings,
      photosBase64: photos,
    );

    final canonicalPayloadJson = jsonEncode(payload.toCanonicalJson());
    final digest = sha256.convert(utf8.encode(canonicalPayloadJson)).toString();

    final envelope = BackupEnvelope(
      format: BackupEnvelope.currentFormat,
      schemaVersion: BackupEnvelope.currentSchemaVersion,
      exportedAtMs: exportedAtMs,
      sha256: digest,
      payload: payload,
    );

    final fullJson = jsonEncode(<String, Object?>{
      'format': envelope.format,
      'schemaVersion': envelope.schemaVersion,
      'exportedAtMs': envelope.exportedAtMs,
      'sha256': envelope.sha256,
      'payload': payload.toCanonicalJson(),
    });

    return (fullJson, envelope);
  }

  /// Parses and strictly validates a backup JSON string BEFORE touching the database.
  AppResult<BackupEnvelope> parseAndVerify(String rawJson) {
    final byteLen = utf8.encode(rawJson).length;
    if (byteLen == 0) {
      return const Err(
        AppError(AppErrorCode.backupCorrupt, 'Backup file is empty.'),
      );
    }
    if (byteLen > InputValidator.maxBackupBytes) {
      return const Err(
        AppError(
          AppErrorCode.backupTooLarge,
          'Backup file is larger than the 10 MB safety limit.',
        ),
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException catch (e) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          'Backup file is not valid JSON.',
          cause: e,
        ),
      );
    }

    if (decoded is! Map) {
      return const Err(
        AppError(AppErrorCode.backupCorrupt, 'Backup root must be a JSON object.'),
      );
    }
    final root = decoded.cast<String, Object?>();

    final format = root['format']?.toString();
    if (format != BackupEnvelope.currentFormat) {
      return const Err(
        AppError(
          AppErrorCode.backupCorrupt,
          'This file is not a Medicine Reminder backup.',
        ),
      );
    }

    final version = (root['schemaVersion'] as num?)?.toInt();
    if (version == null || version <= 0) {
      return const Err(
        AppError(AppErrorCode.backupCorrupt, 'Missing backup schema version.'),
      );
    }
    if (version > BackupEnvelope.currentSchemaVersion) {
      return Err(
        AppError(
          AppErrorCode.backupUnsupportedVersion,
          'Backup was created by a newer app version (v$version). Please update the app.',
        ),
      );
    }

    final expectedSha = root['sha256']?.toString() ?? '';
    final rawPayload = root['payload'];
    if (rawPayload is! Map) {
      return const Err(
        AppError(AppErrorCode.backupCorrupt, 'Backup payload is missing or invalid.'),
      );
    }

    final payloadMap = _migratePayloadIfNeeded(
      rawPayload.cast<String, Object?>(),
      fromVersion: version,
    );

    // Recompute SHA-256 over the exact encoded payload map to detect tampering/truncation.
    final recomputed =
        sha256.convert(utf8.encode(jsonEncode(rawPayload))).toString();
    if (expectedSha.isEmpty || recomputed != expectedSha) {
      return const Err(
        AppError(
          AppErrorCode.backupChecksumMismatch,
          'Backup integrity check failed. The file may be corrupted or edited.',
        ),
      );
    }

    try {
      final rawMeds = payloadMap['medicines'];
      final rawOvs = payloadMap['overrides'];
      final rawLogs = payloadMap['doseLogs'];
      final rawSettings = payloadMap['settings'];
      final rawPhotos = payloadMap['photosBase64'];

      final seenMedIds = <String>{};
      final medicines = (rawMeds is List ? rawMeds : const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map((m) {
            final med = Medicine.fromJson(m.cast<String, Object?>());
            // Defense-in-depth: strip any unsafe photo filename inside imported JSON.
            if (med.photoRelPath != null &&
                !PathGuard.isValidPhotoFilename(med.photoRelPath)) {
              return med.copyWith(clearPhoto: true);
            }
            return med;
          })
          .where((med) => med.id.trim().isNotEmpty && seenMedIds.add(med.id))
          .toList();

      final medIds = seenMedIds;

      final overrides = (rawOvs is List ? rawOvs : const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map((o) => DayOverride.fromJson(o.cast<String, Object?>()))
          .where((o) => medIds.contains(o.medicineId))
          .toList();

      final logs = (rawLogs is List ? rawLogs : const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map((l) => DoseLog.fromJson(l.cast<String, Object?>()))
          .where((l) => medIds.contains(l.medicineId))
          .toList();

      final settings = rawSettings is Map
          ? AppSettings.fromJson(rawSettings.cast<String, Object?>())
          : const AppSettings();

      final photos = <String, String>{};
      if (rawPhotos is Map) {
        for (final entry in rawPhotos.entries) {
          final key = entry.key.toString();
          final val = entry.value?.toString() ?? '';
          if (PathGuard.isValidPhotoFilename(key) && val.isNotEmpty) {
            photos[key] = val;
          }
        }
      }

      final envelope = BackupEnvelope(
        format: format!,
        schemaVersion: version,
        exportedAtMs: (root['exportedAtMs'] as num?)?.toInt() ?? 0,
        sha256: expectedSha,
        payload: BackupPayload(
          medicines: medicines,
          overrides: overrides,
          doseLogs: logs,
          settings: settings,
          photosBase64: photos,
        ),
      );
      return Ok(envelope);
    } on Object catch (e) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          'Backup data could not be decoded safely.',
          cause: e,
        ),
      );
    }
  }

  /// Applies a verified [BackupEnvelope] atomically after writing a safety pre-restore snapshot.
  Future<AppResult<void>> applyRestore(
    BackupEnvelope envelope, {
    File? safetyRollbackFile,
    required int nowMs,
  }) async {
    try {
      if (safetyRollbackFile != null) {
        final (rollbackJson, _) = await createBackupJson(exportedAtMs: nowMs);
        final tmp = File('${safetyRollbackFile.path}.tmp');
        await tmp.writeAsString(rollbackJson, flush: true);
        await tmp.rename(safetyRollbackFile.path);
      }

      if (photoStore != null && envelope.payload.photosBase64.isNotEmpty) {
        await photoStore!.restorePhotosBase64(envelope.payload.photosBase64);
      }

      await repository.replaceAllData(
        medicines: envelope.payload.medicines,
        overrides: envelope.payload.overrides,
        logs: envelope.payload.doseLogs,
        settings: envelope.payload.settings,
      );
      return const Ok(null);
    } on Object catch (e) {
      return Err(
        AppError(AppErrorCode.database, 'Failed to restore backup safely.', cause: e),
      );
    }
  }

  Map<String, Object?> _migratePayloadIfNeeded(
    Map<String, Object?> payload, {
    required int fromVersion,
  }) {
    // Future schema migrations live here (non-destructive forward upgrades).
    return payload;
  }
}
