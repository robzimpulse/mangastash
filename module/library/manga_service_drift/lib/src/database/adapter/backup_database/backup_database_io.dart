import 'dart:typed_data';

import 'package:file/file.dart';

import '../../database.dart';
import '../filesystem/filesystem_io.dart';

/// Copies [database] into a scratch file with `VACUUM INTO` and returns its
/// bytes. The scratch file is deleted in every case, also after an error.
///
/// [directory] is injected by tests; it defaults to [databaseDirectory].
///
/// Example: https://github.com/simolus3/drift/blob/96b3947fc16de99ffe25bcabc124e3b3a7c69571/examples/app/lib/screens/backup/supported.dart#L47-L68
Future<Uint8List> backupDatabase({
  required String dbName,
  required AppDatabase database,
  Future<Directory> Function()? directory,
}) async {
  final parent = await (directory ?? databaseDirectory)();
  final timestamp = DateTime.timestamp().microsecondsSinceEpoch;
  final file = parent.childFile('$timestamp.sqlite');

  // Make sure the directory of the file exists
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }

  // However, the file itself must not exist
  if (await file.exists()) {
    await file.delete();
  }

  try {
    await database.customStatement('VACUUM INTO ?', [file.absolute.path]);
    return await file.readAsBytes();
  } finally {
    if (await file.exists()) await file.delete();
  }
}
