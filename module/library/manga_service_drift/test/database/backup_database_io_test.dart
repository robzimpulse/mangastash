/// Tests for the IO backup adapter: the scratch copy made by `VACUUM INTO`
/// must never stay behind, whether the backup succeeds or fails.
import 'dart:io';

import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/adapter/backup_database/backup_database_io.dart';
import 'package:mocktail/mocktail.dart';

class _MockAppDatabase extends Mock implements AppDatabase {}

void main() {
  late Directory tempDir;
  late _MockAppDatabase database;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('backup_test');
    database = _MockAppDatabase();
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  /// Backs up [database]; [onCopy] stands in for the `VACUUM INTO` statement
  /// and receives the target path.
  Future<List<int>> backup(void Function(String path) onCopy) {
    when(() => database.customStatement(any(), any())).thenAnswer((
      invocation,
    ) async {
      final arguments = invocation.positionalArguments.last as List;
      onCopy(arguments.single as String);
    });
    return backupDatabase(
      dbName: 'testdb',
      database: database,
      directory: () async => LocalFileSystem().directory(tempDir.path),
    );
  }

  test('returns the copy and leaves no file', () async {
    final bytes = await backup((path) => File(path).writeAsBytesSync([1, 2]));

    expect(bytes, [1, 2]);
    expect(tempDir.listSync(), isEmpty);
  });

  test('a failed backup leaves no file', () async {
    await expectLater(
      backup((path) {
        File(path).writeAsBytesSync([1]);
        throw Exception('disk full');
      }),
      throwsA(isA<Exception>()),
    );

    expect(tempDir.listSync(), isEmpty);
  });
}
