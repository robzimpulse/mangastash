import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../web_database/web_database.dart';

/// Opens the active web database of [name] on first use, in shared IndexedDB.
///
/// Databases that a restore replaced are deleted by a start at least 10 minutes
/// after it, see [deleteObsoleteWebDatabases]. [restoredDb] and [onRestored] are
/// not used on the web: `restore_database_web.dart` has already written the
/// restored data into its own database.
QueryExecutor queryExecutor({
  required String name,
  required DriftNativeOptions ioOptions,
  Uint8List? Function()? restoredDb,
  void Function()? onRestored,
}) {
  return LazyDatabase(() async {
    final active = activeWebDatabase(name);
    // Before the first await: a restore that another tab finishes during the
    // open must also reload this tab.
    reloadWhenRestoredElsewhere(base: name, opened: active);
    final probeResult = await WasmDatabase.probe(
      databaseName: active,
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );

    if (!probeResult.availableStorages.contains(
      WasmStorageImplementation.sharedIndexedDb,
    )) {
      throw Exception('IndexedDB is not supported in this environment.');
    }

    final connection = await probeResult.open(
      WasmStorageImplementation.sharedIndexedDb,
      active,
    );
    unawaited(deleteObsoleteWebDatabases(name));
    return connection;
  });
}
