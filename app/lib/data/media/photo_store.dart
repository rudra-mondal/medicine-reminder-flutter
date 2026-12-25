import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../../core/ids/id_generator.dart';
import '../../core/security/path_guard.dart';

/// Safe local thumbnail store keeping medicine photos tiny, binary, and strictly sandboxed.
class PhotoStore {
  PhotoStore(this._photosDir);

  final Directory _photosDir;
  static const int maxPhotoBytes = 512 * 1024; // 512 KB hard cap per thumbnail

  String get directoryPath => _photosDir.path;

  Future<void> ensureExists() async {
    if (!await _photosDir.exists()) {
      await _photosDir.create(recursive: true);
    }
  }

  /// Resolves a validated relative filename or returns `null` if unsafe.
  File? resolveSafe(String? relPath) {
    if (!PathGuard.isValidPhotoFilename(relPath)) return null;
    final full = p.normalize(p.join(_photosDir.path, relPath!));
    if (!p.isWithin(_photosDir.path, full)) return null;
    return File(full);
  }

  /// Atomically stores photo bytes under a generated safe filename.
  Future<String> savePhotoBytes(Uint8List bytes, {String ext = 'jpg'}) async {
    if (bytes.isEmpty || bytes.length > maxPhotoBytes) {
      throw ArgumentError('Photo size must be between 1 and $maxPhotoBytes bytes.');
    }
    await ensureExists();
    final safeExt = ext.toLowerCase() == 'png' ? 'png' : 'jpg';
    final name = 'med_${IdGenerator.uuidV4()}.$safeExt';
    await writeNamedBytes(name, bytes);
    return name;
  }

  /// Restores a validated named thumbnail atomically (temp write + rename).
  Future<void> writeNamedBytes(String filename, Uint8List bytes) async {
    final target = resolveSafe(filename);
    if (target == null) {
      throw ArgumentError('Invalid photo filename rejected.');
    }
    if (bytes.isEmpty || bytes.length > maxPhotoBytes) return;
    await ensureExists();
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
  }

  Future<Uint8List?> readPhotoBytes(String? relPath) async {
    final file = resolveSafe(relPath);
    if (file == null || !await file.exists()) return null;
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
      await writeNamedBytes(entry.key, bytes);
    }
  }

  /// Removes only unreferenced thumbnail files (never deletes photos used by active or archived meds).
  Future<int> pruneOrphanPhotos(Iterable<String?> referencedRelPaths) async {
    if (!await _photosDir.exists()) return 0;
    final keep = referencedRelPaths
        .whereType<String>()
        .where(PathGuard.isValidPhotoFilename)
        .toSet();
    var removed = 0;
    await for (final entity in _photosDir.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!PathGuard.isValidPhotoFilename(name)) continue;
      if (!keep.contains(name)) {
        try {
          await entity.delete();
          removed++;
        } on FileSystemException {
          // Safe skip.
        }
      }
    }
    return removed;
  }
}
