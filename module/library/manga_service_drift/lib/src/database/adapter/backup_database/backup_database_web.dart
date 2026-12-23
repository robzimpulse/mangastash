import 'dart:typed_data';

import '../../database.dart';
import '../web_database/web_database.dart';

/// Returns the bytes of the active web database of [dbName].
Future<Uint8List> backupDatabase({
  required String dbName,
  required AppDatabase database,
}) {
  return readWebDatabase(activeWebDatabase(dbName));
}
