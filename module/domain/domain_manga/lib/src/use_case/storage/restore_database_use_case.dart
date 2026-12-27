// RestoreDatabaseUseCase: restores the database from backup bytes for the
// Data Storage screen's restore action, so ui_more does not depend on
// AppDatabase directly (#222). Throws when the restore fails; the caller
// shows the error.
//
// A backup has the rows of the stored images, but not their files, so a restore
// also asks for an image check at the next start: see SyncImageStorageUseCase
// (#321).
//
// Usage: `await useCase.execute(data: bytes);`, then restart the app.
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';

import '../../exception/restore_running_exception.dart';
import 'sync_image_storage_use_case.dart';

class RestoreDatabaseUseCase {
  final AppDatabase _database;
  final SharedPreferencesAsync _storage;

  /// Set until a restore fails. After a success it stays set: the app must
  /// restart, and the restart builds a new use case.
  bool _isRunning = false;

  RestoreDatabaseUseCase({required this._database, required this._storage});

  /// Throws [RestoreRunningException] when a restore was started before and
  /// has not failed: the user can leave the restore screen, open it again and
  /// start a second one (#296).
  Future<void> execute({required Uint8List data}) async {
    if (_isRunning) throw const RestoreRunningException();
    _isRunning = true;
    try {
      // Before the restore: the app can be closed directly after it.
      await _storage.setBool(SyncImageStorageUseCase.pendingKey, true);
      await _database.restore(data: data);
      // On web, another tab that starts during the restore uses up the first
      // mark, for the old database.
      await _storage.setBool(SyncImageStorageUseCase.pendingKey, true);
    } catch (_) {
      _isRunning = false;
      rethrow;
    }
  }
}
