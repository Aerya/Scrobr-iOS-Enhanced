import 'dart:io';

/// The temporary copies this app hands to Android's share sheet: data exports
/// (`scrob-export-<stamp>.zip`) and admin database backups
/// (`scrob_backup_<stamp>.bak`). Nothing else in the temp folder is touched.
///
/// The share result only says the sheet was dismissed; the chosen target
/// (Messages, Files, another app...) may still open the file just after. A
/// copy the sheet read in place could already be deleted, so the newest copy
/// is kept until the next export or app start.
class SharedExports {
  static final _export = RegExp(r'^scrob-export(?:-[A-Za-z0-9._-]+)?\.zip$');
  static final _backup = RegExp(r'^scrob_backup_[\w-]+\.bak$');

  static bool isExportCopy(String name) => _export.hasMatch(name);

  static bool isBackupCopy(String name) => _backup.hasMatch(name);

  static bool isShareableCopy(String name) =>
      isExportCopy(name) || isBackupCopy(name);

  /// Name of the newest export or backup copy in [directory], or null. That
  /// copy is never deleted by [cleanStale]: the share sheet cannot tell
  /// whether the chosen target is still opening it.
  static Future<String?> newestShareableCopy(Directory directory) async {
    List<FileSystemEntity> entries;
    try {
      entries = await directory.list(followLinks: false).toList();
    } on FileSystemException {
      return null;
    }
    String? newest;
    DateTime? newestAt;
    for (final entry in entries) {
      final name = entry.uri.pathSegments.last;
      if (entry is! File || !isShareableCopy(name)) continue;
      try {
        final modified = await entry.lastModified();
        if (newestAt == null || modified.isAfter(newestAt)) {
          newestAt = modified;
          newest = name;
        }
      } on FileSystemException {
        // Cannot age it; it is not the one we protect.
      }
    }
    return newest;
  }

  /// Deletes stale copies in [directory] except names in [protect]. Only
  /// regular files matching the export or backup pattern are removed; the
  /// directory and everything else in it are left alone. Returns the names
  /// removed.
  static Future<List<String>> cleanStale(
    Directory directory, {
    Set<String> protect = const {},
  }) async {
    final removed = <String>[];
    List<FileSystemEntity> entries;
    try {
      entries = await directory.list(followLinks: false).toList();
    } on FileSystemException {
      return removed;
    }
    for (final entry in entries) {
      final name = entry.uri.pathSegments.last;
      if (!isShareableCopy(name) || protect.contains(name)) continue;
      if (entry is! File) continue;
      // Only this directory's own files, never a link pointing elsewhere.
      if (entry.parent.absolute.path != directory.absolute.path) continue;
      try {
        await entry.delete();
        removed.add(name);
      } on FileSystemException {
        // Something else is using it; try again next time.
      }
    }
    return removed;
  }

  /// Deletes one copy (also used when sharing failed before the sheet
  /// opened, so no target can be reading it).
  static Future<bool> removeQuietly(String path) async {
    final name = path.split(RegExp(r'[/\\]')).last;
    if (!isShareableCopy(name)) return false;
    try {
      final file = File(path);
      if (!await file.exists()) return true;
      await file.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
