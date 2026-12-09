// RestoreDatabaseUseCase: restores the database from backup bytes for the
// Data Storage screen's restore action, so ui_more does not depend on
// AppDatabase directly (#222). Throws when the restore fails; the caller
// shows the error.
//
// Usage: `await useCase.execute(data: bytes);`
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';

class RestoreDatabaseUseCase {
  final AppDatabase _database;

  const RestoreDatabaseUseCase({required this._database});

  Future<void> execute({required Uint8List data}) =>
      _database.restore(data: data);
}
