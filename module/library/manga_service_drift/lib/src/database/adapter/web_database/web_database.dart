/// The browser calls for the web databases: read, restore, switch and clean
/// up. The names come from `web_database_names.dart`.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart';

import 'web_database_names.dart';

/// The path of the database file inside an IndexedDB database. drift always
/// uses this path.
const _path = '/database';

/// The error of a restore whose copy does not equal the backup.
const _incomplete = 'The restored copy is incomplete';

/// The database each base name was opened with last, see
/// [reloadWhenRestoredElsewhere].
final _openedNames = <String, String>{};

/// The name of the IndexedDB database that holds the current data of [base].
String activeWebDatabase(String base) {
  final names = WebDatabaseNames(base);
  return names.active(window.localStorage.getItem(names.storageKey));
}

/// Reads the database [name] out of IndexedDB and returns its bytes. The
/// file and the file system are closed in every case, also after an error.
///
/// Example: https://github.com/simolus3/drift/issues/3511#issuecomment-2755611490
Future<Uint8List> readWebDatabase(String name) async {
  // Manually open the file system previously used
  final fs = await IndexedDbFileSystem.open(dbName: name);
  try {
    final (file: file, outFlags: _) = fs.xOpen(Sqlite3Filename(_path), 0);
    try {
      final blob = Uint8List(file.xFileSize());
      file.xRead(blob, 0);
      return blob;
    } finally {
      file.xClose();
    }
  } finally {
    await fs.close();
  }
}

/// Writes [data] into a new database and makes it the active one of [base].
///
/// The current database is not touched. The switch is one `localStorage`
/// write after the copy was read back and compared, so an interruption at any
/// moment leaves either the complete old data or the complete new data. The
/// caller must restart the app to open the new database.
///
/// Throws a [StateError] when the copy is not complete, for example because
/// the disk is full, or when another tab restored a backup in the meantime.
/// After any error the active database does not change.
Future<void> restoreWebDatabase({
  required String base,
  required Uint8List data,
}) async {
  final names = WebDatabaseNames(base);
  final stored = window.localStorage.getItem(names.storageKey);
  final name = names.next(stored: stored, now: DateTime.now());
  try {
    await _writeWebDatabase(name, data);
    // The file system writes in the background and its flush() succeeds even
    // after a failed write, so only the stored bytes prove the copy.
    if (!listEquals(await readWebDatabase(name), data)) {
      throw StateError(_incomplete);
    }
    // Another tab restored in the meantime: do not replace its newer data.
    if (window.localStorage.getItem(names.storageKey) != stored) {
      throw StateError('Another tab restored a backup');
    }
    window.localStorage.setItem(names.storageKey, name);
  } catch (_) {
    // Two tabs that restore in the same millisecond use the same name.
    if (activeWebDatabase(base) != name) _requestDelete(name);
    rethrow;
  }
}

/// Writes [data] as the database file of [name].
///
/// The file is created in a first, separate session. A write to a file whose
/// creation failed never ends in `package:sqlite3`, and flush() then waits
/// forever; the second session sees the missing file instead.
Future<void> _writeWebDatabase(String name, Uint8List data) async {
  final created = await IndexedDbFileSystem.open(dbName: name);
  try {
    created
        .xOpen(Sqlite3Filename(_path), SqlFlag.SQLITE_OPEN_CREATE)
        .file
        .xClose();
    await created.flush();
  } finally {
    await created.close();
  }

  final fs = await IndexedDbFileSystem.open(dbName: name);
  try {
    if (fs.xAccess(_path, 0) == 0) throw StateError(_incomplete);
    fs.xOpen(Sqlite3Filename(_path), 0).file
      ..xWrite(data, 0)
      ..xClose();
    await fs.flush();
  } finally {
    await fs.close();
  }
}

/// Asks the browser to delete the databases of [base] that
/// [WebDatabaseNames.obsolete] lists: older than the active one, and not
/// before 10 minutes after the restore. A database that is still open in
/// another tab or in drift's shared worker goes away when its last connection
/// closes.
///
/// It never throws, and does nothing in a browser that cannot list its
/// databases.
Future<void> deleteObsoleteWebDatabases(String base) async {
  try {
    final factory = window.indexedDB;
    if (!factory.has('databases')) return;
    final existing = (await factory.databases().toDart).toDart;
    final names = WebDatabaseNames(base);
    names
        .obsolete(
          stored: window.localStorage.getItem(names.storageKey),
          existing: existing.map((database) => database.name),
          now: DateTime.now(),
        )
        .forEach(_requestDelete);
  } catch (_) {
    // An old copy only uses disk space; the next start tries again.
  }
}

/// Sends the delete of [name] and does not wait for it.
///
/// The delete functions of drift and `package:sqlite3` must not be used here:
/// while a connection is open the browser sends "blocked", and both then read
/// `request.error`, which throws because the request is still pending.
void _requestDelete(String name) => window.indexedDB.deleteDatabase(name);

/// Reloads the page when another tab restores a backup of [base], because
/// this tab still shows the database [opened].
///
/// Call it before each open, directly after [activeWebDatabase] and without an
/// `await` in between, so that no restore is missed. Only the first call per
/// page load adds a listener; later calls, after an app restart, only update
/// [opened]. The tab that restores gets no event itself.
void reloadWhenRestoredElsewhere({
  required String base,
  required String opened,
}) {
  final isListening = _openedNames.containsKey(base);
  _openedNames[base] = opened;
  if (isListening) return;
  final storageKey = WebDatabaseNames(base).storageKey;
  window.addEventListener(
    'storage',
    (StorageEvent event) {
      if (event.key != storageKey) return;
      if (activeWebDatabase(base) == _openedNames[base]) return;
      window.location.reload();
    }.toJS,
  );
}
