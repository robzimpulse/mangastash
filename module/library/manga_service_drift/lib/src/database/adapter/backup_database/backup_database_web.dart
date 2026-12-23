import 'dart:typed_data';

import 'package:sqlite3/wasm.dart';

import '../../database.dart';

/// Reads the database [dbName] out of IndexedDB and returns its bytes. The
/// file and the file system are closed in every case, also after an error.
///
/// Example: https://github.com/simolus3/drift/issues/3511#issuecomment-2755611490
Future<Uint8List> backupDatabase({
  required String dbName,
  required AppDatabase database,
}) async {
  // Manually open the file system previously used
  final fs = await IndexedDbFileSystem.open(dbName: dbName);
  try {
    const path = '/database'; // Drift will always use this path.

    final (file: file, outFlags: _) = fs.xOpen(Sqlite3Filename(path), 0);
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
