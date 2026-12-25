/// Validates relative media filenames, export names, and `.medr` archive entry paths.
abstract final class PathGuard {
  static final RegExp _photoNamePattern =
      RegExp(r'^med_[a-f0-9-]{8,64}\.(jpg|jpeg|png)$');

  static final RegExp _safeReportNamePattern =
      RegExp(r'^[a-zA-Z0-9._-]{1,80}\.(txt|csv|json|medr)$');

  static final RegExp _medrExtensionPattern =
      RegExp(r'^[^/\\\u0000]+\.medr$', caseSensitive: false);

  /// Returns true only for safe generated medicine photo basenames.
  static bool isValidPhotoFilename(String? name) {
    if (name == null || name.isEmpty) return false;
    if (name.contains('/') || name.contains('\\') || name.contains('..')) {
      return false;
    }
    if (name.contains('\u0000')) return false;
    return _photoNamePattern.hasMatch(name);
  }

  /// Returns true only if [name] ends strictly in `.medr` with a non-empty basename.
  static bool isMedrFilename(String? name) {
    if (name == null || name.trim().isEmpty) return false;
    final trimmed = name.trim();
    if (trimmed.contains('\u0000')) return false;
    // Allow callers passing just basename; reject bare ".medr" or hidden empty stem.
    final base = trimmed.split(RegExp(r'[/\\]')).last;
    if (base.toLowerCase() == '.medr') return false;
    return _medrExtensionPattern.hasMatch(base);
  }

  /// Strictly whitelists archive entry paths inside `.medr` (blocks zip-slip & junk files).
  static bool isSafeMedrEntryPath(String rawPath) {
    if (rawPath.isEmpty || rawPath.contains('\u0000')) return false;
    if (rawPath.startsWith('/') || rawPath.startsWith('\\')) return false;
    if (rawPath.contains('\\') || rawPath.contains('..') || rawPath.contains('//')) {
      return false;
    }
    if (rawPath == 'manifest.json' || rawPath == 'data.json') return true;
    if (rawPath.startsWith('photos/')) {
      final photoName = rawPath.substring('photos/'.length);
      return isValidPhotoFilename(photoName);
    }
    return false;
  }

  static bool isValidExportFilename(String? name) {
    if (name == null || name.isEmpty) return false;
    if (name.contains('/') || name.contains('\\') || name.contains('..')) {
      return false;
    }
    if (name.contains('\u0000')) return false;
    return _safeReportNamePattern.hasMatch(name);
  }

  /// Strips unsafe characters to build a safe export basename.
  static String safeExportFilename(String stem, String extension) {
    final ext = extension.toLowerCase().replaceAll('.', '');
    final cleanStem = stem
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final truncated = cleanStem.length > 60 ? cleanStem.substring(0, 60) : cleanStem;
    return '${truncated.isEmpty ? 'export' : truncated}.$ext';
  }
}
