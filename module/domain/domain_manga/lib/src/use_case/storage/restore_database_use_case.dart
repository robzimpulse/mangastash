// RestoreDatabaseUseCase: restores the database from backup bytes for the
// Data Storage screen's restore action, so ui_more does not depend on
// AppDatabase directly (#222). Throws when the restore fails; the caller
// shows the error.
//
// Usage: `await useCase.execute(data: bytes);`, then restart the app.
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';

import '../../exception/restore_running_exception.dart';

class RestoreDatabaseUseCase {
  final AppDatabase _database;

  /// Set until a restore fails. After a success it stays set: the app must
  /// restart, and the restart builds a new use case.
  bool _isRunning = false;

  RestoreDatabaseUseCase({required this._database});

  /// Throws [RestoreRunningException] when a restore was started before and
  /// has not failed: the user can leave the restore screen, open it again and
  /// start a second one (#296).
  Future<void> execute({required Uint8List data}) async {
    if (_isRunning) throw const RestoreRunningException();
    _isRunning = true;
    try {
      await _database.restore(data: data);
    } catch (_) {
      _isRunning = false;
      rethrow;
    }
  }
}
