import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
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

/// Ultra-compressed, per-file SHA-256 verified `.medr` archive backup & restore engine.
///
/// Archive layout (ZIP):
/// - `manifest.json`  (Deflate level 9 — format signature, schema v2, per-entry SHA-256)
/// - `data.json`      (Deflate level 9 — medicines, overrides, doseLogs, settings; zero base64)
/// - `photos/*.jpg|png` (STORE / no double-compression — raw binary thumbnails)
class BackupService {
  const BackupService({
    required this.repository,
    this.photoStore,
  });

  final MedicineRepository repository;
  final PhotoStore? photoStore;

  static const int _zipLocalHeaderP = 0x50;
  static const int _zipLocalHeaderK = 0x4B;
  static const int _zipLocalHeader3 = 0x03;
  static const int _zipLocalHeader4 = 0x04;

  static final RegExp _sha256Hex = RegExp(r'^[a-f0-9]{64}$');

  /// Builds a compressed `.medr` ZIP archive containing structured JSON and raw binary photos.
  Future<(Uint8List archiveBytes, BackupEnvelope envelope)> createMedrArchive({
    required int exportedAtMs,
    String appVersion = '1.0.0',
  }) async {
    final medicines = await repository.getMedicines(includeDeleted: true);
    final overrides = await repository.getAllOverrides();
    final logs = await repository.getAllLogs();
    final settings = await repository.getSettings();
    final photos = photoStore == null
        ? const <String, Uint8List>{}
        : await photoStore!.exportReferencedPhotosBytes(
            medicines.map((m) => m.photoRelPath),
          );

    final payload = BackupPayload(
      medicines: medicines,
      overrides: overrides,
      doseLogs: logs,
      settings: settings,
      photosBytes: photos,
    );

    final dataBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload.toDataJson())));
    final dataSha = sha256.convert(dataBytes).toString();

    final sortedPhotoKeys = photos.keys.toList()..sort();
    final photoSha256s = <String, String>{};
    for (final name in sortedPhotoKeys) {
      photoSha256s[name] = sha256.convert(photos[name]!).toString();
    }

    final manifestMap = <String, Object?>{
      'format': BackupEnvelope.currentFormat,
      'schemaVersion': BackupEnvelope.currentSchemaVersion,
      'appVersion': appVersion,
      'exportedAtMs': exportedAtMs,
      'counts': <String, int>{
        'medicines': medicines.length,
        'overrides': overrides.length,
        'doseLogs': logs.length,
        'photos': photos.length,
      },
      'dataSha256': dataSha,
      'photoSha256s': photoSha256s,
    };
    final manifestBytes = Uint8List.fromList(utf8.encode(jsonEncode(manifestMap)));

    final archive = Archive()
      ..addFile(ArchiveFile.bytes('manifest.json', manifestBytes))
      ..addFile(ArchiveFile.bytes('data.json', dataBytes));

    for (final name in sortedPhotoKeys) {
      final raw = photos[name]!;
      // Already-compressed JPEG/PNG bytes use STORE to avoid wasting CPU/battery on low-RAM phones.
      archive.addFile(ArchiveFile.noCompress('photos/$name', raw.length, raw));
    }

    final encoded = ZipEncoder().encodeBytes(
      archive,
      level: DeflateLevel.bestCompression,
      modified: DateTime.fromMillisecondsSinceEpoch(exportedAtMs, isUtc: true),
    );

    final envelope = BackupEnvelope(
      format: BackupEnvelope.currentFormat,
      schemaVersion: BackupEnvelope.currentSchemaVersion,
      appVersion: appVersion,
      exportedAtMs: exportedAtMs,
      dataSha256: dataSha,
      photoSha256s: photoSha256s,
      payload: payload,
    );

    return (encoded, envelope);
  }

  /// Strictly validates extension, magic bytes, entry whitelist, zip-bomb caps,
  /// manifest schema, and every SHA-256 digest BEFORE touching SQLite or disk.
  AppResult<BackupEnvelope> parseAndVerifyMedr({
    required String filename,
    required Uint8List archiveBytes,
    bool isBangla = false,
  }) {
    if (!PathGuard.isMedrFilename(filename)) {
      return Err(
        AppError(
          AppErrorCode.backupInvalidExtension,
          isBangla
              ? 'শুধু বৈধ .medr ব্যাকআপ ফাইল বেছে নিন।'
              : 'Only valid .medr backup files are supported.',
        ),
      );
    }

    if (archiveBytes.isEmpty) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla ? 'ব্যাকআপ ফাইলটি খালি।' : 'Backup file is empty.',
        ),
      );
    }

    if (archiveBytes.length > InputValidator.maxMedrCompressedBytes) {
      return Err(
        AppError(
          AppErrorCode.backupTooLarge,
          isBangla
              ? 'ব্যাকআপ ফাইলটি 15 MB সীমার চেয়ে বড়।'
              : 'Backup file exceeds the 15 MB safety limit.',
        ),
      );
    }

    if (!_hasZipMagic(archiveBytes)) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla
              ? 'এটি একটি বৈধ .medr ব্যাকআপ ফাইল নয়।'
              : 'This file is not a valid .medr archive.',
        ),
      );
    }

    final Archive decodedArchive;
    try {
      decodedArchive = ZipDecoder().decodeBytes(
        archiveBytes,
        verify: true,
        throwOnError: true,
      );
    } on Object catch (e) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla
              ? 'ব্যাকআপ আর্কাইভটি ক্ষতিগ্রস্ত বা খোলা যায়নি।'
              : 'Backup archive is corrupted and could not be opened.',
          cause: e,
        ),
      );
    }

    if (decodedArchive.files.length > InputValidator.maxMedrEntries) {
      return Err(
        AppError(
          AppErrorCode.backupTooLarge,
          isBangla
              ? 'ব্যাকআপ ফাইলে অতিরিক্ত ফাইল রয়েছে।'
              : 'Backup archive contains too many entries.',
        ),
      );
    }

    final seenNames = <String>{};
    var totalUncompressed = 0;
    Uint8List? manifestBytes;
    Uint8List? dataBytes;
    final extractedPhotos = <String, Uint8List>{};

    for (final entry in decodedArchive.files) {
      if (entry.isSymbolicLink) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla
                ? 'অনিরাপদ ব্যাকআপ ফাইল বাতিল করা হয়েছে।'
                : 'Unsafe archive entry (symlink) rejected.',
          ),
        );
      }

      final name = entry.name;
      if (!entry.isFile) {
        // Allow only a benign `photos/` directory marker if a ZIP tool added one.
        if (name == 'photos/') continue;
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla
                ? 'ব্যাকআপ ফাইলে অননুমোদিত ফোল্ডার পাওয়া গেছে।'
                : 'Unexpected directory inside .medr archive.',
          ),
        );
      }

      if (!PathGuard.isSafeMedrEntryPath(name)) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla
                ? 'ব্যাকআপ ফাইলে অনিরাপদ পাথ পাওয়া গেছে।'
                : 'Unsafe file path rejected inside .medr archive.',
          ),
        );
      }

      if (!seenNames.add(name)) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla
                ? 'ব্যাকআপ ফাইলে ডুপ্লিকেট ফাইল পাওয়া গেছে।'
                : 'Duplicate entry detected inside .medr archive.',
          ),
        );
      }

      // Check declared size before extracting to prevent zip-bomb allocation.
      final declaredSize = entry.size;
      if (declaredSize < 0 ||
          declaredSize > InputValidator.maxMedrUncompressedTotalBytes) {
        return Err(
          AppError(
            AppErrorCode.backupTooLarge,
            isBangla
                ? 'ব্যাকআপ ফাইলটি খুব বড় হয়ে গেছে।'
                : 'Archive entry exceeds uncompressed safety cap.',
          ),
        );
      }

      final Uint8List content;
      try {
        content = entry.content;
      } on Object catch (e) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla
                ? 'ব্যাকআপের ভেতরের ফাইল পড়া যায়নি।'
                : 'Failed to read an entry inside .medr archive.',
            cause: e,
          ),
        );
      }

      totalUncompressed += content.length;
      if (totalUncompressed > InputValidator.maxMedrUncompressedTotalBytes) {
        return Err(
          AppError(
            AppErrorCode.backupTooLarge,
            isBangla
                ? 'ব্যাকআপ ফাইলটি 25 MB সীমা পার করেছে।'
                : 'Expanded archive exceeds the 25 MB safety limit.',
          ),
        );
      }

      if (name == 'manifest.json') {
        if (content.length > InputValidator.maxMedrManifestBytes) {
          return Err(
            AppError(
              AppErrorCode.backupTooLarge,
              isBangla ? 'মেনিফেস্ট ফাইলটি খুব বড়।' : 'Backup manifest is too large.',
            ),
          );
        }
        manifestBytes = content;
      } else if (name == 'data.json') {
        if (content.length > InputValidator.maxBackupBytes) {
          return Err(
            AppError(
              AppErrorCode.backupTooLarge,
              isBangla
                  ? 'ব্যাকআপ ডেটা 10 MB সীমার চেয়ে বড়।'
                  : 'Backup data exceeds the 10 MB safety limit.',
            ),
          );
        }
        dataBytes = content;
      } else if (name.startsWith('photos/')) {
        if (content.isEmpty || content.length > PhotoStore.maxPhotoBytes) {
          return Err(
            AppError(
              AppErrorCode.backupTooLarge,
              isBangla
                  ? 'ব্যাকআপের একটি ছবি 512 KB সীমার চেয়ে বড়।'
                  : 'A thumbnail inside the backup exceeds the 512 KB cap.',
            ),
          );
        }
        final photoName = name.substring('photos/'.length);
        extractedPhotos[photoName] = content;
      }
    }

    if (manifestBytes == null || dataBytes == null) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla
              ? 'এটি সম্পূর্ণ Medicine Reminder ব্যাকআপ নয়।'
              : 'This file is missing required Medicine Reminder backup data.',
        ),
      );
    }

    final Map<String, Object?> manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestBytes));
      if (decoded is! Map) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla ? 'ব্যাকআপ মেনিফেস্ট সঠিক নয়।' : 'Invalid backup manifest.',
          ),
        );
      }
      manifest = decoded.cast<String, Object?>();
    } on Object catch (e) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla ? 'ব্যাকআপ মেনিফেস্ট পড়া যায়নি।' : 'Backup manifest is unreadable.',
          cause: e,
        ),
      );
    }

    final format = manifest['format']?.toString();
    if (format != BackupEnvelope.currentFormat) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla
              ? 'এটি Medicine Reminder এর ব্যাকআপ নয়।'
              : 'This file is not a Medicine Reminder .medr backup.',
        ),
      );
    }

    final version = (manifest['schemaVersion'] as num?)?.toInt();
    if (version == null || version <= 0) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla ? 'ব্যাকআপ ভার্সন পাওয়া যায়নি।' : 'Missing backup schema version.',
        ),
      );
    }
    if (version > BackupEnvelope.currentSchemaVersion) {
      return Err(
        AppError(
          AppErrorCode.backupUnsupportedVersion,
          isBangla
              ? 'এই ব্যাকআপটি নতুন অ্যাপ ভার্সনে (v$version) তৈরি হয়েছে। অ্যাপ আপডেট করুন।'
              : 'Backup was created by a newer app version (v$version). Please update the app.',
        ),
      );
    }

    final expectedDataSha = manifest['dataSha256']?.toString().toLowerCase() ?? '';
    final actualDataSha = sha256.convert(dataBytes).toString();
    if (!_sha256Hex.hasMatch(expectedDataSha) || actualDataSha != expectedDataSha) {
      return Err(
        AppError(
          AppErrorCode.backupChecksumMismatch,
          isBangla
              ? 'ব্যাকআপের ডেটা নষ্ট বা পরিবর্তিত হয়েছে।'
              : 'Backup data integrity check failed. The file may be corrupted or modified.',
        ),
      );
    }

    final rawPhotoShas = manifest['photoSha256s'];
    final expectedPhotoShas = <String, String>{};
    if (rawPhotoShas is Map) {
      for (final entry in rawPhotoShas.entries) {
        final photoName = entry.key.toString();
        final digest = entry.value?.toString().toLowerCase() ?? '';
        if (!PathGuard.isValidPhotoFilename(photoName) ||
            !_sha256Hex.hasMatch(digest)) {
          return Err(
            AppError(
              AppErrorCode.backupCorrupt,
              isBangla
                  ? 'ব্যাকআপের ছবির তালিকা সঠিক নয়।'
                  : 'Invalid thumbnail checksum entry in backup manifest.',
            ),
          );
        }
        expectedPhotoShas[photoName] = digest;
      }
    }

    // Reject missing photos, tampered photo bytes, or unlisted extra files in photos/.
    if (extractedPhotos.length != expectedPhotoShas.length) {
      return Err(
        AppError(
          AppErrorCode.backupChecksumMismatch,
          isBangla
              ? 'ব্যাকআপের ছবির সাথে তালিকার মিল নেই।'
              : 'Backup thumbnail inventory does not match manifest.',
        ),
      );
    }
    for (final entry in expectedPhotoShas.entries) {
      final raw = extractedPhotos[entry.key];
      if (raw == null || sha256.convert(raw).toString() != entry.value) {
        return Err(
          AppError(
            AppErrorCode.backupChecksumMismatch,
            isBangla
                ? 'ব্যাকআপের একটি ছবি নষ্ট বা পরিবর্তিত হয়েছে।'
                : 'Thumbnail integrity check failed inside .medr backup.',
          ),
        );
      }
    }

    try {
      final decodedData = jsonDecode(utf8.decode(dataBytes));
      if (decodedData is! Map) {
        return Err(
          AppError(
            AppErrorCode.backupCorrupt,
            isBangla ? 'ব্যাকআপ ডেটা সঠিক ফরম্যাটে নেই।' : 'Backup data root must be an object.',
          ),
        );
      }
      final payloadMap = _migratePayloadIfNeeded(
        decodedData.cast<String, Object?>(),
        fromVersion: version,
      );

      final rawMeds = payloadMap['medicines'];
      final rawOvs = payloadMap['overrides'];
      final rawLogs = payloadMap['doseLogs'];
      final rawSettings = payloadMap['settings'];

      final seenMedIds = <String>{};
      final medicines = (rawMeds is List ? rawMeds : const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map((m) {
            final med = Medicine.fromJson(m.cast<String, Object?>());
            // Defense-in-depth: clear unsafe or missing photo references so UI falls back cleanly.
            if (med.photoRelPath != null &&
                (!PathGuard.isValidPhotoFilename(med.photoRelPath) ||
                    !extractedPhotos.containsKey(med.photoRelPath))) {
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

      final envelope = BackupEnvelope(
        format: format!,
        schemaVersion: version,
        appVersion: manifest['appVersion']?.toString() ?? '1.0.0',
        exportedAtMs: (manifest['exportedAtMs'] as num?)?.toInt() ?? 0,
        dataSha256: expectedDataSha,
        photoSha256s: expectedPhotoShas,
        payload: BackupPayload(
          medicines: medicines,
          overrides: overrides,
          doseLogs: logs,
          settings: settings,
          photosBytes: extractedPhotos,
        ),
      );
      return Ok(envelope);
    } on Object catch (e) {
      return Err(
        AppError(
          AppErrorCode.backupCorrupt,
          isBangla
              ? 'ব্যাকআপ ডেটা পড়া যায়নি।'
              : 'Backup data could not be decoded safely.',
          cause: e,
        ),
      );
    }
  }

  /// Applies a verified [BackupEnvelope] atomically after writing a safety pre-restore `.medr` snapshot.
  Future<AppResult<void>> applyRestore(
    BackupEnvelope envelope, {
    File? safetyRollbackFile,
    required int nowMs,
    String appVersion = '1.0.0',
  }) async {
    try {
      if (safetyRollbackFile != null) {
        final (rollbackBytes, _) = await createMedrArchive(
          exportedAtMs: nowMs,
          appVersion: appVersion,
        );
        final tmp = File('${safetyRollbackFile.path}.tmp');
        await tmp.writeAsBytes(rollbackBytes, flush: true);
        await tmp.rename(safetyRollbackFile.path);
      }

      if (photoStore != null && envelope.payload.photosBytes.isNotEmpty) {
        await photoStore!.restorePhotosBytes(envelope.payload.photosBytes);
      }

      await repository.replaceAllData(
        medicines: envelope.payload.medicines,
        overrides: envelope.payload.overrides,
        logs: envelope.payload.doseLogs,
        settings: envelope.payload.settings,
      );

      // Clean up stale pre-restore photos so storage stays lean.
      if (photoStore != null) {
        try {
          await photoStore!.pruneOrphanPhotos(
            envelope.payload.medicines.map((m) => m.photoRelPath),
          );
        } on Object {
          // Non-fatal maintenance.
        }
      }
      return const Ok(null);
    } on Object catch (e) {
      return Err(
        AppError(AppErrorCode.database, 'Failed to restore backup safely.', cause: e),
      );
    }
  }

  static bool _hasZipMagic(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == _zipLocalHeaderP &&
        bytes[1] == _zipLocalHeaderK &&
        bytes[2] == _zipLocalHeader3 &&
        bytes[3] == _zipLocalHeader4;
  }

  Map<String, Object?> _migratePayloadIfNeeded(
    Map<String, Object?> payload, {
    required int fromVersion,
  }) {
    // Future non-destructive schema migrations live here.
    return payload;
  }
}
