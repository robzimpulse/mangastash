/// Tests for the IO restore adapter: restore must validate the incoming
/// bytes, stash them for the next app start, never close the live
/// database, and leave no scratch files behind.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:file/file.dart' as fs;
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/adapter/restore_database/restore_database_io.dart';
import 'package:manga_service_drift/src/database/backup/validate_backup.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqlite3/sqlite3.dart';

import '../drift/database/generated/schema_v7.dart';

class _MockAppDatabase extends Mock implements AppDatabase {}

class _MockExecutor extends Mock implements Executor {}

class _MockDirectory extends Mock implements fs.Directory {}

class _MockFile extends Mock implements fs.File {}

void main() {
  late Directory tempDir;
  late _MockAppDatabase database;
  late _MockExecutor executor;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('restore_test');
    Executor.getBackup();
    database = _MockAppDatabase();
    when(() => database.close()).thenAnswer((_) async {});
    when(() => database.schemaVersion).thenReturn(7);
    executor = _MockExecutor();
    final fs = LocalFileSystem();
    when(
      () => executor.databaseDirectory(),
    ).thenAnswer((_) async => fs.directory(tempDir.path));
    when(
      () => executor.databaseFile(),
    ).thenAnswer(
      (_) async => fs.directory(tempDir.path).childFile('live.sqlite'),
    );
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  /// Builds real v7 backup bytes so restore's validation accepts them.
  ///
  /// Drift sets `user_version` while creating the generated v7 schema, which
  /// is what a backup produced by the current app would contain.
  Future<Uint8List> validDatabaseBytes() async {
    final sourceDir = await Directory.systemTemp.createTemp('restore_src');
    final file = File('${sourceDir.path}/source.sqlite');
    final db = DatabaseAtV7(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final bytes = file.readAsBytesSync();
    sourceDir.deleteSync(recursive: true);
    return bytes;
  }

  test('stashes validated bytes for restart and never closes the database', () async {
    final bytes = await validDatabaseBytes();

    await restoreDatabase(data: bytes, database: database, executor: executor);

    verifyNever(() => database.close());
    expect(Executor.getBackup(), equals(bytes));
  });

  test('leaves no scratch files behind on success', () async {
    final bytes = await validDatabaseBytes();

    await restoreDatabase(data: bytes, database: database, executor: executor);

    expect(tempDir.listSync(), isEmpty);
  });

  test('throws on corrupt bytes and leaves no scratch files', () async {
    final corrupt = Uint8List.fromList(List.generate(64, (i) => i % 256));
    // SQLite can leave side files next to both scratch files.
    final directory = _MockDirectory();
    when(() => directory.childFile(any())).thenAnswer((invocation) {
      final name = invocation.positionalArguments.single as String;
      final file = LocalFileSystem().directory(tempDir.path).childFile(name);
      if (name.endsWith('.sqlite')) {
        for (final suffix in ['-journal', '-wal', '-shm']) {
          File('${file.path}$suffix').writeAsStringSync('side file');
        }
      }
      return file;
    });
    when(() => executor.databaseDirectory()).thenAnswer((_) async => directory);

    await expectLater(
      restoreDatabase(data: corrupt, database: database, executor: executor),
      throwsA(isA<InvalidBackupException>()),
    );
    expect(Executor.getBackup() == null, isTrue);
    expect(tempDir.listSync(), isEmpty);
  });

  group('a scratch file that cannot be deleted', () {
    late _MockFile stuck;

    setUp(() {
      stuck = _MockFile();
      when(stuck.exists).thenAnswer((_) async => true);
      when(stuck.delete).thenThrow(const FileSystemException('delete failed'));
      final directory = _MockDirectory();
      when(() => directory.childFile(any())).thenAnswer((invocation) {
        final name = invocation.positionalArguments.single as String;
        if (name.endsWith('-journal')) return stuck;
        return LocalFileSystem().directory(tempDir.path).childFile(name);
      });
      when(
        () => executor.databaseDirectory(),
      ).thenAnswer((_) async => directory);
    });

    test('does not hide a rejected backup', () async {
      final corrupt = Uint8List.fromList(List.generate(64, (i) => i % 256));

      await expectLater(
        restoreDatabase(data: corrupt, database: database, executor: executor),
        throwsA(isA<InvalidBackupException>()),
      );
      verify(stuck.delete).called(2);
      expect(tempDir.listSync(), isEmpty);
    });

    test('does not fail an accepted backup', () async {
      final bytes = await validDatabaseBytes();

      await restoreDatabase(
        data: bytes,
        database: database,
        executor: executor,
      );

      verify(stuck.delete).called(2);
      expect(Executor.getBackup(), equals(bytes));
      expect(tempDir.listSync(), isEmpty);
    });
  });

  test('reports a damaged database as an invalid backup', () async {
    final bytes = await validDatabaseBytes();
    // Keep the header page and overwrite the pages behind it.
    bytes.fillRange(4096, bytes.length, 0xFF);

    await expectLater(
      restoreDatabase(data: bytes, database: database, executor: executor),
      throwsA(isA<InvalidBackupException>()),
    );
    expect(tempDir.listSync(), isEmpty);
  });

  test('rethrows other SQLite errors', () async {
    final sourceDir = await Directory.systemTemp.createTemp('restore_other');
    final source = File('${sourceDir.path}/other.sqlite');
    // The copy fails with SQLITE_ERROR: the collation is unknown there.
    sqlite3.open(source.path)
      ..createCollation(name: 'custom', function: (a, b) => 0)
      ..execute('CREATE TABLE t(id TEXT COLLATE custom UNIQUE)')
      ..dispose();
    final bytes = source.readAsBytesSync();
    sourceDir.deleteSync(recursive: true);

    await expectLater(
      restoreDatabase(data: bytes, database: database, executor: executor),
      throwsA(isA<SqliteException>()),
    );
    expect(tempDir.listSync(), isEmpty);
  });

  test('rejects a non-MangaStash sqlite file and stages nothing', () async {
    final sourceDir = await Directory.systemTemp.createTemp('restore_foreign');
    final source = File('${sourceDir.path}/foreign.sqlite');
    final foreign = sqlite3.open(source.path);
    foreign.execute('CREATE TABLE t(id)');
    foreign.dispose();
    final bytes = source.readAsBytesSync();
    sourceDir.deleteSync(recursive: true);

    await expectLater(
      restoreDatabase(data: bytes, database: database, executor: executor),
      throwsA(isA<InvalidBackupException>()),
    );
    expect(Executor.getBackup() == null, isTrue);
    expect(tempDir.listSync(), isEmpty);
  });
}
