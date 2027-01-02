import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Suffixes of the files SQLite keeps next to a database file.
const _sideSuffixes = ['-wal', '-shm', '-journal'];

/// Replaces the live `<directoryPath>/<name>.sqlite` file with [data].
///
/// [data] is first written to `<name>.sqlite.restored`. The old database is
/// then moved to `<name>.sqlite.preRestore`, main file first, and its side
/// files (`-wal`, `-shm`, `-journal`) follow under the same suffix, so SQLite
/// still pairs them and none can corrupt the restored file. The last rename
/// puts the new file at the live name; until then the live name stays empty,
/// which is how [recoverInterruptedRestore] knows the swap did not finish.
///
/// Any error puts the old database back and is rethrown.
///
/// Called from [queryExecutor] when a pending restore was stashed by
/// `restore_database_io.dart`; the database is opened right after.
///
/// [rename] is injected by tests to simulate rename failures; it defaults
/// to [File.rename].
Future<void> seedRestoredDatabase({
  required Uint8List data,
  required String directoryPath,
  required String name,
  Future<File> Function(File file, String newPath)? rename,
}) async {
  final renameFile =
      rename ?? (File file, String newPath) => file.rename(newPath);
  final live = File('$directoryPath/$name.sqlite');
  final aside = File('${live.path}.preRestore');
  final temp = File('${live.path}.restored');
  try {
    await temp.writeAsBytes(data, flush: true);
    if (await live.exists()) {
      // A side copy left by an earlier restore must not pair with the file
      // moved next, so a failed delete stops the restore here.
      for (final suffix in _sideSuffixes) {
        final stale = File('${aside.path}$suffix');
        if (await stale.exists()) await stale.delete();
      }
      await renameFile(live, aside.path);
    }
    for (final suffix in _sideSuffixes) {
      final side = File('${live.path}$suffix');
      if (await side.exists()) {
        await renameFile(side, '${aside.path}$suffix');
      }
    }
    await renameFile(temp, live.path);
  } catch (_) {
    await _deleteIfPossible(temp);
    try {
      await recoverInterruptedRestore(directoryPath: directoryPath, name: name);
    } catch (_) {
      // The first error is the one worth rethrowing; the next open tries the
      // recovery again.
    }
    rethrow;
  }
  await recoverInterruptedRestore(directoryPath: directoryPath, name: name);
}

/// Finishes or undoes a restore of `<directoryPath>/<name>.sqlite` that
/// stopped halfway. Call it before every open of the database.
///
/// Without a live file, the old copy made by [seedRestoredDatabase] moves
/// back: side files first and the main file last, so an interrupted recovery
/// starts again on the next open. With a live file, the restore either never
/// moved anything or finished, so the old copy and the temp file are deleted.
///
/// Throws when the old copy cannot be moved back. The database must not be
/// opened then: an empty file at the live name would make the next call
/// delete the old copy. Leftovers that cannot be deleted are ignored.
Future<void> recoverInterruptedRestore({
  required String directoryPath,
  required String name,
}) async {
  final live = File('$directoryPath/$name.sqlite');
  final aside = File('${live.path}.preRestore');
  if (!await live.exists() && await aside.exists()) {
    for (final suffix in _sideSuffixes) {
      final side = File('${aside.path}$suffix');
      if (await side.exists()) await side.rename('${live.path}$suffix');
    }
    await aside.rename(live.path);
  }
  await _deleteIfPossible(File('${live.path}.restored'));
  await _deleteIfPossible(aside);
  for (final suffix in _sideSuffixes) {
    await _deleteIfPossible(File('${aside.path}$suffix'));
  }
}

/// Deletes [file] when it exists and ignores a failed delete.
Future<void> _deleteIfPossible(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // The leftover is harmless; the next open tries again.
  }
}

/// Opens the native database [name] on first use.
///
/// When [ioOptions] names a directory, an interrupted restore is recovered
/// first. The bytes of [restoredDb], if any, then replace the database file,
/// and [onRestored] is called after that. [restoredDb] is read at the open, not
/// before, so a restore that failed or was not reached stays pending for the
/// next open (#376).
QueryExecutor queryExecutor({
  required String name,
  required DriftNativeOptions ioOptions,
  Uint8List? Function()? restoredDb,
  void Function()? onRestored,
}) {
  return LazyDatabase(() async {
    // drift_flutter types the resolver as Future<Object> so the file also
    // compiles for web; on IO it always resolves to a dart:io Directory.
    final directory =
        (await ioOptions.databaseDirectory?.call()) as Directory?;
    if (directory != null) {
      await recoverInterruptedRestore(
        directoryPath: directory.path,
        name: name,
      );
      final data = restoredDb?.call();
      if (data != null) {
        await seedRestoredDatabase(
          data: data,
          directoryPath: directory.path,
          name: name,
        );
        onRestored?.call();
      }
    }
    return driftDatabase(name: name, native: ioOptions);
  });
}
