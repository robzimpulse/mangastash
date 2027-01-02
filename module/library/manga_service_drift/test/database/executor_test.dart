// Tests for Executor: the database folder, and a pending restore
// (`Executor.setBackup`), which must stay until it is written (#376).
//
// Run with: fvm flutter test test/database/executor_test.dart
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockPathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String path;

  MockPathProviderPlatform(this.path);

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

/// Opens the database in [file] instead of the one of the app.
class _FileExecutor extends Executor {
  const _FileExecutor(this.file);

  final File file;

  @override
  QueryExecutor build() => NativeDatabase(file);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('databaseDirectory() exists without pre-creation (#104)', () async {
    const fs = LocalFileSystem();
    final tempDir = await fs.systemTempDirectory.createTemp('executor_test');
    PathProviderPlatform.instance = MockPathProviderPlatform(tempDir.path);
    addTearDown(() => tempDir.delete(recursive: true));

    final directory = await Executor().databaseDirectory();

    // On web the fs_shim backend starts empty: FileDao.directory()'s
    // non-recursive create() only works when this root already exists,
    // matching drift's NativeDatabase which creates missing parents.
    expect(await directory.exists(), isTrue);
    expect(directory.path, endsWith('mangastash-local'));
  });

  group('pending restore (#376)', () {
    late Directory root;
    late Uint8List backup;

    Future<void> addManga(AppDatabase db, String title) => db
        .into(db.mangaTables)
        .insert(MangaTablesCompanion(id: Value(title), title: Value(title)));

    Future<List<String?>> titles(AppDatabase db) async {
      return [for (final e in await db.select(db.mangaTables).get()) e.title];
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('executor_test');
      addTearDown(() => root.delete(recursive: true));
      PathProviderPlatform.instance = MockPathProviderPlatform(root.path);

      final file = File('${root.path}/backup.sqlite');
      final db = AppDatabase(executor: _FileExecutor(file));
      await addManga(db, 'restored');
      await db.close();
      backup = file.readAsBytesSync();
      Executor.setBackup(backup);
      addTearDown(Executor.getBackup);
    });

    test('a start that never opens the database keeps the backup', () async {
      await const Executor().build().close();

      expect(Executor.getBackup(), backup);
    });

    test('a failed restore works on the next try', () async {
      // A folder with the name of the temporary file makes the write fail.
      final blocker = Directory(
        '${root.path}/mangastash-local/mangastash-local.sqlite.restored',
      )..createSync(recursive: true);
      final failed = AppDatabase(executor: const Executor());
      await expectLater(titles(failed), throwsA(isA<FileSystemException>()));
      blocker.deleteSync();

      final db = AppDatabase(executor: const Executor());

      expect(await titles(db), ['restored']);
      expect(Executor.getBackup(), isNull);
      await db.close();
    });

    test('a second database does not restore again', () async {
      final first = AppDatabase(executor: const Executor());
      final second = AppDatabase(executor: const Executor());
      await addManga(first, 'new');
      await first.close();

      expect(await titles(second), unorderedEquals(['restored', 'new']));
      await second.close();
    });
  });
}
