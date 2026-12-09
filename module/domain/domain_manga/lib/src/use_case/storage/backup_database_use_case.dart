// BackupDatabaseUseCase: dumps the whole Drift database to bytes for the
// Data Storage screen's backup action, so ui_more does not depend on
// AppDatabase directly (#222).
//
// Usage: `final bytes = await useCase.execute();`
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';

class BackupDatabaseUseCase {
  final AppDatabase _database;

  const BackupDatabaseUseCase({required this._database});

  Future<Uint8List> execute() => _database.backup();
}
