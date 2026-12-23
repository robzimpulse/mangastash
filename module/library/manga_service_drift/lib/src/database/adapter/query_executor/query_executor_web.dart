import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Opens the web database [name] on first use, in shared IndexedDB.
///
/// [restoredDb], if given, replaces the existing database. This is not safe
/// against an interruption: the old database is deleted first and the new
/// bytes are only in memory, so both are lost when the tab closes in the
/// middle.
QueryExecutor queryExecutor({
  required String name,
  required DriftNativeOptions ioOptions,
  Uint8List? restoredDb,
}) {
  return LazyDatabase(() async {
    final probeResult = await WasmDatabase.probe(
      databaseName: name,
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );

    // Must run before the delete below: without this storage nothing can
    // replace the old database.
    if (!probeResult.availableStorages.contains(
      WasmStorageImplementation.sharedIndexedDb,
    )) {
      throw Exception('IndexedDB is not supported in this environment.');
    }

    // A pending restore only seeds a newly created database, so the
    // existing one must be deleted first. Normal launches keep it.
    if (restoredDb != null) {
      for (final database in probeResult.existingDatabases) {
        if (database.$1 == WebStorageApi.indexedDb && database.$2 == name) {
          await probeResult.deleteDatabase(database);
          break;
        }
      }
    }

    return probeResult.open(
      WasmStorageImplementation.sharedIndexedDb,
      name,
      initializeDatabase: () => restoredDb,
    );
  });
}
