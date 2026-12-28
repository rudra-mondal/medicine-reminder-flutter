import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../../core/ids/id_generator.dart';
import '../../core/security/path_guard.dart';

/// Tracks staged backup thumbnails so restore only swaps files after SQLite commits.
class StagedPhotoRestore {
  StagedPhotoRestore._({
    required this.stageDir,
    required this.backupDir,
    required this.stagedNames,
  });

  final Directory stageDir;
  final Directory backupDir;
  final List<String> stagedNames;
}

/// Safe local thumbnail store keeping medicine photos tiny, binary, and strictly sandboxed.
class PhotoStore {
  PhotoStore(this._photosDir);

  final Directory _photosDir;
  static const int maxPhotoBytes = 512 * 1024; // 512 KB hard cap per thumbnail
  static const Duration orphanGraceWindow = Duration(minutes: 10);

  String get directoryPath => _photosDir.path;

  Future<void> ensureExists() async {
    if (!await _photosDir.exists()) {
      await _photosDir.create(recursive: true);
    }
  }

  /// Validates JPEG (`FF D8 FF`) or PNG (`89 50 4E 47 0D 0A 1A 0A`) magic bytes.
  static bool isValidImageBytes(Uint8List bytes) {
    if (bytes.length < 8) return false;
    // JPEG magic
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // PNG magic
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return true;
    }
    return false;
  }

  /// Resolves a validated relative filename or returns `null` if unsafe or symlink-escaped.
  File? resolveSafe(String? relPath) {
    if (!PathGuard.isValidPhotoFilename(relPath)) return null;
    final full = p.normalize(p.join(_photosDir.path, relPath!));
    if (!p.isWithin(_photosDir.path, full)) return null;
    try {
      if (_photosDir.existsSync()) {
        final canonicalRoot = _photosDir.resolveSymbolicLinksSync();
        final candidate = File(full);
        if (FileSystemEntity.typeSync(full, followLinks: false) ==
            FileSystemEntityType.link) {
          return null;
        }
        if (candidate.existsSync()) {
          final canonicalFile = candidate.resolveSymbolicLinksSync();
          if (!p.isWithin(canonicalRoot, canonicalFile)) return null;
        }
      }
    } on FileSystemException {
      return null;
    }
    return File(full);
  }

  /// Atomically stores photo bytes under a generated safe filename.
  Future<String> savePhotoBytes(Uint8List bytes, {String ext = 'jpg'}) async {
    if (bytes.isEmpty || bytes.length > maxPhotoBytes) {
      throw ArgumentError('Photo size must be between 1 and $maxPhotoBytes bytes.');
    }
    if (!isValidImageBytes(bytes)) {
      throw ArgumentError('Unsupported or corrupt image data.');
    }
    await ensureExists();
    final safeExt = (bytes[0] == 0x89 && bytes[1] == 0x50)
        ? 'png'
        : (ext.toLowerCase() == 'png' && bytes[0] != 0xFF ? 'png' : 'jpg');
    final name = 'med_${IdGenerator.uuidV4()}.$safeExt';
    await writeNamedBytes(name, bytes);
    return name;
  }

  /// Restores a validated named thumbnail atomically (unique temp write + rename).
  Future<void> writeNamedBytes(String filename, Uint8List bytes) async {
    final target = resolveSafe(filename);
    if (target == null) {
      throw ArgumentError('Invalid photo filename rejected.');
    }
    if (bytes.isEmpty || bytes.length > maxPhotoBytes) return;
    if (!isValidImageBytes(bytes)) {
      throw ArgumentError('Invalid image magic bytes rejected.');
    }
    await ensureExists();
    final tmp = File('${target.path}.${IdGenerator.uuidV4()}.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target.path);
    } on Object {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } on Object {
          // Best-effort cleanup.
        }
      }
      rethrow;
    }
  }

  Future<Uint8List?> readPhotoBytes(String? relPath) async {
    final file = resolveSafe(relPath);
    if (file == null || !await file.exists()) return null;
    final length = await file.length();
    if (length <= 0 || length > maxPhotoBytes) return null;
    return file.readAsBytes();
  }

  /// Exports referenced thumbnail files as raw binary bytes (zero base64 overhead).
  Future<Map<String, Uint8List>> exportReferencedPhotosBytes(
    Iterable<String?> relPaths,
  ) async {
    final out = <String, Uint8List>{};
    for (final rel in relPaths) {
      if (rel == null || !PathGuard.isValidPhotoFilename(rel)) continue;
      if (out.containsKey(rel)) continue;
      final bytes = await readPhotoBytes(rel);
      if (bytes != null && bytes.isNotEmpty && bytes.length <= maxPhotoBytes) {
        out[rel] = bytes;
      }
    }
    return out;
  }

  /// Restores raw binary thumbnail bytes atomically, skipping unsafe or oversized entries.
  Future<void> restorePhotosBytes(Map<String, Uint8List> photos) async {
    for (final entry in photos.entries) {
      if (!PathGuard.isValidPhotoFilename(entry.key)) continue;
      final bytes = entry.value;
      if (bytes.isEmpty || bytes.length > maxPhotoBytes) continue;
      if (!isValidImageBytes(bytes)) continue;
      await writeNamedBytes(entry.key, bytes);
    }
  }

  /// Stage verified restore thumbnails into an isolated sibling directory before DB commit.
  Future<StagedPhotoRestore> stagePhotosBytes(Map<String, Uint8List> photos) async {
    await ensureExists();
    final token = IdGenerator.uuidV4();
    final stageDir = Directory(p.join(_photosDir.parent.path, '.restore_stage_$token'));
    final backupDir = Directory(p.join(_photosDir.parent.path, '.restore_bak_$token'));
    await stageDir.create(recursive: true);
    final stagedNames = <String>[];
    try {
      for (final entry in photos.entries) {
        if (!PathGuard.isValidPhotoFilename(entry.key)) continue;
        final bytes = entry.value;
        if (bytes.isEmpty || bytes.length > maxPhotoBytes) continue;
        if (!isValidImageBytes(bytes)) {
          throw ArgumentError('Invalid image bytes in restore archive.');
        }
        final target = File(p.join(stageDir.path, entry.key));
        await target.writeAsBytes(bytes, flush: true);
        stagedNames.add(entry.key);
      }
      return StagedPhotoRestore._(
        stageDir: stageDir,
        backupDir: backupDir,
        stagedNames: stagedNames,
      );
    } on Object {
      await discardStagedPhotos(
        StagedPhotoRestore._(
          stageDir: stageDir,
          backupDir: backupDir,
          stagedNames: stagedNames,
        ),
      );
      rethrow;
    }
  }

  /// Moves staged photos into place after DB commit; rolls back previous files on I/O failure.
  Future<void> commitStagedPhotos(StagedPhotoRestore staged) async {
    await ensureExists();
    final movedOriginals = <String>[];
    final installedNew = <String>[];
    try {
      for (final name in staged.stagedNames) {
        final dest = resolveSafe(name);
        if (dest == null) continue;
        if (await dest.exists()) {
          if (!await staged.backupDir.exists()) {
            await staged.backupDir.create(recursive: true);
          }
          await dest.rename(p.join(staged.backupDir.path, name));
          movedOriginals.add(name);
        }
        final src = File(p.join(staged.stageDir.path, name));
        await src.rename(dest.path);
        installedNew.add(name);
      }
    } on Object {
      // Best-effort rollback of installed files and originals.
      for (final name in installedNew) {
        final dest = resolveSafe(name);
        if (dest != null && await dest.exists()) {
          try {
            await dest.delete();
          } on Object {
            // Ignore.
          }
        }
      }
      for (final name in movedOriginals) {
        final origBak = File(p.join(staged.backupDir.path, name));
        final dest = resolveSafe(name);
        if (dest != null && await origBak.exists()) {
          try {
            await origBak.rename(dest.path);
          } on Object {
            // Ignore.
          }
        }
      }
      rethrow;
    } finally {
      await discardStagedPhotos(staged);
    }
  }

  /// Removes temporary staging & backup directories safely.
  Future<void> discardStagedPhotos(StagedPhotoRestore staged) async {
    for (final dir in <Directory>[staged.stageDir, staged.backupDir]) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } on Object {
        // Best-effort cleanup.
      }
    }
  }

  /// Removes only unreferenced thumbnail files older than [graceWindow] and stale `.tmp` files.
  /// Never deletes photos used by active or archived meds or followed symlinks.
  Future<int> pruneOrphanPhotos(
    Iterable<String?> referencedRelPaths, {
    Duration graceWindow = orphanGraceWindow,
    DateTime? now,
  }) async {
    if (!await _photosDir.exists()) return 0;
    final cutoff = (now ?? DateTime.now()).subtract(graceWindow);
    final keep = referencedRelPaths
        .whereType<String>()
        .where(PathGuard.isValidPhotoFilename)
        .toSet();
    var removed = 0;
    await for (final entity in _photosDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final isStaleTmp = name.endsWith('.tmp');
      if (!isStaleTmp && !PathGuard.isValidPhotoFilename(name)) continue;
      if (!isStaleTmp && keep.contains(name)) continue;
      try {
        if (graceWindow > Duration.zero) {
          final modified = await entity.lastModified();
          if (modified.isAfter(cutoff)) continue;
        }
        await entity.delete();
        removed++;
      } on FileSystemException {
        // Safe skip.
      }
    }
    return removed;
  }
}
