import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/shared_exports.dart';
import 'package:scrobr/main.dart';

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('scrobr_exports_test_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

void main() {
  test('only this app\'s export and backup names are matched', () {
    expect(
      SharedExports.isExportCopy('scrob-export-2027-01-01T10-00-00.zip'),
      isTrue,
    );
    expect(
      SharedExports.isBackupCopy('scrob_backup_2027-01-01T10-00-00.bak'),
      isTrue,
    );
    expect(SharedExports.isShareableCopy('scrob-export.zip'), isTrue);
    expect(SharedExports.isExportCopy('scrobr-export-1.zip'), isFalse);
    expect(SharedExports.isExportCopy('scrob-export-1.zip.bak'), isFalse);
    expect(SharedExports.isExportCopy('scrob_backup_1.bak'), isFalse);
    expect(SharedExports.isBackupCopy('scrob_backup-1.bak'), isFalse);
    expect(SharedExports.isShareableCopy('notes.zip'), isFalse);
    expect(SharedExports.isShareableCopy('scrob-export-dir'), isFalse);
  });

  test(
    'cleaning removes stale copies but keeps the newest and other files',
    () async {
      final dir = _tempDir();
      final oldExport = File('${dir.path}/scrob-export-2027-01-01T10-00-00.zip')
        ..writeAsStringSync('old export');
      final oldBackup = File('${dir.path}/scrob_backup_2027-01-01T09-00-00.bak')
        ..writeAsStringSync('old backup');
      final newest = File('${dir.path}/scrob-export-2027-01-02T10-00-00.zip')
        ..writeAsStringSync('newest');
      final other = File('${dir.path}/other.zip')..writeAsStringSync('keep');
      final otherBak = File('${dir.path}/scrob_backup.bak')
        ..writeAsStringSync('keep');
      final folder = Directory('${dir.path}/scrob-export-folder')..createSync();
      oldExport.setLastModifiedSync(DateTime(2027, 1, 1));
      oldBackup.setLastModifiedSync(DateTime(2027, 1, 1, 9));
      newest.setLastModifiedSync(DateTime(2027, 1, 2));

      final protected = await SharedExports.newestShareableCopy(dir);
      expect(protected, 'scrob-export-2027-01-02T10-00-00.zip');
      final removed = await SharedExports.cleanStale(
        dir,
        protect: {protected!},
      );

      expect(removed..sort(), [
        'scrob-export-2027-01-01T10-00-00.zip',
        'scrob_backup_2027-01-01T09-00-00.bak',
      ]);
      expect(oldExport.existsSync(), isFalse);
      expect(oldBackup.existsSync(), isFalse);
      // The newest copy may still be open in a share target; it is kept.
      expect(newest.existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(otherBak.existsSync(), isTrue);
      // The folder holding them is never deleted.
      expect(folder.existsSync(), isTrue);
      expect(dir.existsSync(), isTrue);
    },
  );

  test('repeated exports keep only the newest copy each time', () async {
    final dir = _tempDir();
    final first = File('${dir.path}/scrob-export-2027-01-01T10-00-00.zip')
      ..writeAsStringSync('first')
      ..setLastModifiedSync(DateTime(2027, 1, 1));
    expect(
      await SharedExports.newestShareableCopy(dir),
      first.uri.pathSegments.last,
    );
    final second = File('${dir.path}/scrob-export-2027-01-02T10-00-00.zip')
      ..writeAsStringSync('second')
      ..setLastModifiedSync(DateTime(2027, 1, 2));
    final keep = await SharedExports.newestShareableCopy(dir);
    expect(keep, second.uri.pathSegments.last);
    await SharedExports.cleanStale(dir, protect: {keep!});
    expect(first.existsSync(), isFalse);
    expect(second.existsSync(), isTrue);
  });

  test('without a protected copy everything export-named is removed', () async {
    final dir = _tempDir();
    final keep = File('${dir.path}/keep.txt')..writeAsStringSync('keep');
    final stale = File('${dir.path}/scrob-export-x.zip')
      ..writeAsStringSync('x');
    final removed = await SharedExports.cleanStale(dir);
    expect(removed, ['scrob-export-x.zip']);
    expect(stale.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
  });

  test('a failed share deletes only that copy', () async {
    final dir = _tempDir();
    final failed = File('${dir.path}/scrob-export-2027-01-03T10-00-00.zip')
      ..writeAsStringSync('failed');
    final newest = File('${dir.path}/scrob-export-2027-01-02T10-00-00.zip')
      ..writeAsStringSync('newest');
    final other = File('${dir.path}/keep.zip')..writeAsStringSync('keep');
    expect(await SharedExports.removeQuietly(failed.path), isTrue);
    expect(failed.existsSync(), isFalse);
    expect(newest.existsSync(), isTrue);
    // Never deletes a file outside the app's export/backup pattern.
    expect(await SharedExports.removeQuietly(other.path), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test(
    'app start cleanup removes leftovers but keeps the newest copy',
    () async {
      final dir = _tempDir();
      final old = File('${dir.path}/scrob-export-2027-01-01T10-00-00.zip')
        ..writeAsStringSync('old')
        ..setLastModifiedSync(DateTime(2027, 1, 1));
      final oldBackup = File('${dir.path}/scrob_backup_2027-01-01T09-00-00.bak')
        ..writeAsStringSync('old backup')
        ..setLastModifiedSync(DateTime(2027, 1, 1));
      final newest = File('${dir.path}/scrob-export-2027-01-02T10-00-00.zip')
        ..writeAsStringSync('newest')
        ..setLastModifiedSync(DateTime(2027, 1, 2));
      final other = File('${dir.path}/notes.txt')..writeAsStringSync('keep');
      await cleanSharedExports(dir);
      expect(old.existsSync(), isFalse);
      expect(oldBackup.existsSync(), isFalse);
      expect(newest.existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(dir.existsSync(), isTrue);
    },
  );

  test('a missing temp folder is not an error', () async {
    final dir = _tempDir();
    final missing = Directory('${dir.path}/gone');
    expect(await SharedExports.newestShareableCopy(missing), isNull);
    expect(await SharedExports.cleanStale(missing), isEmpty);
  });
}
