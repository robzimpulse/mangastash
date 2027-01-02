import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:file/file.dart';
import 'package:log_box_persistent_storage_drift/log_box_persistent_storage_drift.dart';
import 'package:meta/meta.dart';

import 'adapter/filesystem/filesystem_adapter.dart'
    if (dart.library.js_interop) 'adapter/filesystem/filesystem_web.dart'
    if (dart.library.io) 'adapter/filesystem/filesystem_io.dart'
    as fs;
import 'adapter/query_executor/query_executor_adapter.dart'
    if (dart.library.js_interop) 'adapter/query_executor/query_executor_web.dart'
    if (dart.library.io) 'adapter/query_executor/query_executor_io.dart';

class Executor {
  final DriftQueryInterceptor? _interceptor;
  final String _name;

  static Uint8List? _backup;

  /// Keeps [backup] for the next open of a database made by [build], which
  /// replaces the database file with it. It stays until the file is written, so
  /// Retry after a failed start tries the restore again; an app restart drops
  /// it and opens the old database. Used on IO platforms only: a web restore
  /// writes its own database in `restore_database_web.dart`.
  static void setBackup(Uint8List backup) {
    _backup = backup;
  }

  /// Returns the pending backup and drops it.
  @visibleForTesting
  static Uint8List? getBackup() {
    final data = _backup;
    _backup = null;
    return data;
  }

  const Executor({
    this._interceptor,
    this._name = 'mangastash-local',
  });

  QueryExecutor build() {
    final executor = queryExecutor(
      name: databaseName,
      restoredDb: () => _backup,
      onRestored: () => _backup = null,
      ioOptions: DriftNativeOptions(
        databaseDirectory: () => databaseDirectory(),
      ),
    );
    final interceptor = _interceptor;
    if (interceptor != null) return executor.interceptWith(interceptor);
    return executor;
  }

  /// The database root, created (recursively) before it is handed out.
  ///
  /// On IO, drift's `NativeDatabase` creates missing parent directories
  /// itself; the web query executor never opens `ioOptions`, so this method
  /// must guarantee the directory exists or `FileDao.directory()`'s
  /// non-recursive `create()` throws on first use (issue #104).
  Future<Directory> databaseDirectory() async {
    return (await fs.databaseDirectory())
        .childDirectory(_name)
        .create(recursive: true);
  }

  Future<File> databaseFile() async {
    return (await databaseDirectory()).childFile('$_name.sqlite');
  }

  /// The base name of the database. On the web, the open database has another
  /// name after a restore, see `WebDatabaseNames`.
  String get databaseName => _name;
}
