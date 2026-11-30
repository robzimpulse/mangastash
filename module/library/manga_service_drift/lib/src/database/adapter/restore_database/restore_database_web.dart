import 'dart:typed_data';

import 'package:sqlite3/wasm.dart';

import '../../backup/validate_backup.dart';
import '../../database.dart';
import '../../executor.dart';

/// Validates the backup [data] and stashes it for the next app start via
/// [Executor.setBackup]; the seeded delete-and-reopen happens in
/// `query_executor_web.dart`.
///
/// The live IndexedDB database is never closed or modified here: the bytes are
/// opened in `sqlite3.wasm` over an in-memory VFS and validated first, so a
/// rejected file throws before [Executor.setBackup] is reached and nothing
/// destructive can happen.
///
/// Throws [InvalidBackupException] when [data] is not a working MangaStash
/// backup (and surfaces wasm load / open failures as their own errors).
Future<void> restoreDatabase({
  required Uint8List data,
  required AppDatabase database,
  required Executor executor,
}) async {
  final sqlite = await WasmSqlite3.loadFromUrl(Uri.parse('sqlite3.wasm'));
  final vfs = InMemoryFileSystem(
    name: 'restore-validate-${DateTime.now().microsecondsSinceEpoch}',
  );
  sqlite.registerVirtualFileSystem(vfs);
  CommonDatabase? db;
  try {
    vfs
        .xOpen(
          Sqlite3Filename('/backup.sqlite'),
          SqlFlag.SQLITE_OPEN_CREATE | SqlFlag.SQLITE_OPEN_READWRITE,
        )
        .file
      ..xWrite(data, 0)
      ..xClose();
    db = sqlite.open('/backup.sqlite', vfs: vfs.name);
    validateBackup(db, schemaVersion: database.schemaVersion);
  } finally {
    db?.dispose();
    sqlite.unregisterVirtualFileSystem(vfs);
  }
  Executor.setBackup(data);
}
