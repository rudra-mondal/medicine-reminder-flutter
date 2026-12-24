/// Validates relative media filenames and backup names against path traversal.
abstract final class PathGuard {
  static final RegExp _photoNamePattern =
      RegExp(r'^med_[a-f0-9-]{8,64}\.(jpg|jpeg|png)$');

  static final RegExp _safeReportNamePattern =
      RegExp(r'^[a-zA-Z0-9._-]{1,80}\.(txt|csv|json)$');

  /// Returns true only for safe generated medicine photo basenames.
  static bool isValidPhotoFilename(String? name) {
    if (name == null || name.isEmpty) return false;
    if (name.contains('/') || name.contains('\\') || name.contains('..')) {
      return false;
    }
    if (name.contains('\u0000')) return false;
    return _photoNamePattern.hasMatch(name);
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
