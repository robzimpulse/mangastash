/// Tests for the IO restore adapter: restore must validate the incoming
/// bytes, stash them for the next app start, never close the live
/// database, and leave no scratch files behind.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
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

    await expectLater(
      restoreDatabase(data: corrupt, database: database, executor: executor),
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
