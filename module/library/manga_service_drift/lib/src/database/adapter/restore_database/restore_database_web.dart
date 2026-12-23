import 'dart:typed_data';

import 'package:sqlite3/wasm.dart';

import '../../backup/validate_backup.dart';
import '../../database.dart';
import '../../executor.dart';
import '../web_database/web_database.dart';

/// Validates the backup [data] and copies it into a new database with
/// [restoreWebDatabase]; the next app start opens that database.
///
/// The live IndexedDB database is never closed or modified here: the bytes are
/// opened in `sqlite3.wasm` over an in-memory VFS and validated first, so a
/// rejected file throws before anything is written.
///
/// Throws [InvalidBackupException] when [data] is not a working MangaStash
/// backup (and surfaces wasm load / open / write failures as their own
/// errors). After any error the current data stays in use.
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
  await restoreWebDatabase(base: executor.databaseName, data: data);
}
