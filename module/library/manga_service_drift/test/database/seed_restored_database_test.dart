/// Tests for the IO query-executor seeding: a pending restore must replace
/// the live database file atomically and move its journal side files out of
/// the way, and a restore that failed or was interrupted must end with either
/// the complete old database or the complete new one.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/src/database/adapter/query_executor/query_executor_io.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqlite3/sqlite3.dart';

class _MockFile extends Mock implements File {}

/// The files of the old database, each with its own content.
const _oldFiles = {
  'testdb.sqlite': 'old-live',
  'testdb.sqlite-wal': 'old-wal',
  'testdb.sqlite-shm': 'old-shm',
  'testdb.sqlite-journal': 'old-journal',
};

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('seed_test');
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  /// Writes [files] (name to content) into the database directory.
  void writeFiles(Map<String, String> files) {
    for (final MapEntry(:key, :value) in files.entries) {
      File('${tempDir.path}/$key').writeAsStringSync(value);
    }
  }

  /// Reads every file of the database directory as name to content.
  Map<String, String> readFiles() => {
    for (final file in tempDir.listSync().whereType<File>())
      file.uri.pathSegments.last: file.readAsStringSync(),
  };

  /// Builds a real SQLite file whose table `t` holds the single row [id].
  Future<Uint8List> databaseBytes(int id) async {
    final sourceDir = await Directory.systemTemp.createTemp('seed_src');
    final db = sqlite3.open('${sourceDir.path}/src.sqlite');
    db.execute('CREATE TABLE t (id INTEGER); INSERT INTO t VALUES ($id);');
    db.dispose();
    final bytes = File('${sourceDir.path}/src.sqlite').readAsBytesSync();
    sourceDir.deleteSync(recursive: true);
    return bytes;
  }

  /// Opens the database through [queryExecutor] and reads the rows of `t`.
  Future<List<Map<String, Object?>>> openAndRead({
    Uint8List? restoredDb,
  }) async {
    final executor = queryExecutor(
      name: 'testdb',
      restoredDb: () => restoredDb,
      ioOptions: DriftNativeOptions(
        databaseDirectory: () async => Directory(tempDir.path),
        tempDirectoryPath: () async => tempDir.path,
        shareAcrossIsolates: false,
      ),
    );
    await executor.ensureOpen(_RawUser());
    final rows = await executor.runSelect('SELECT id FROM t', []);
    await executor.close();
    return rows;
  }

  test('replaces the live file and removes stale journals', () async {
    final data = Uint8List.fromList(List.generate(32, (i) => i));
    File('${tempDir.path}/testdb.sqlite').writeAsStringSync('old-live');
    File('${tempDir.path}/testdb.sqlite-wal').writeAsStringSync('wal');
    File('${tempDir.path}/testdb.sqlite-shm').writeAsStringSync('shm');
    File('${tempDir.path}/testdb.sqlite-journal').writeAsStringSync('journal');

    await seedRestoredDatabase(
      data: data,
      directoryPath: tempDir.path,
      name: 'testdb',
    );

    expect(File('${tempDir.path}/testdb.sqlite').readAsBytesSync(), data);
    expect(File('${tempDir.path}/testdb.sqlite-wal').existsSync(), isFalse);
    expect(File('${tempDir.path}/testdb.sqlite-shm').existsSync(), isFalse);
    expect(File('${tempDir.path}/testdb.sqlite-journal').existsSync(), isFalse);
    expect(
      File('${tempDir.path}/testdb.sqlite.restored').existsSync(),
      isFalse,
    );
    expect(
      File('${tempDir.path}/testdb.sqlite.preRestore').existsSync(),
      isFalse,
    );
  });

  /// Seeds a restore whose rename to a path ending with [failsAt] throws.
  Future<void> seedWithFailingRename(String failsAt) => seedRestoredDatabase(
    data: Uint8List.fromList(List.generate(32, (i) => i)),
    directoryPath: tempDir.path,
    name: 'testdb',
    rename: (file, newPath) async {
      if (newPath.endsWith(failsAt)) {
        throw const FileSystemException('rename failed');
      }
      return file.rename(newPath);
    },
  );

  /// Matches the error thrown by [seedWithFailingRename], so an error of the
  /// rollback cannot take its place.
  final throwsRenameFailed = throwsA(
    isA<FileSystemException>().having(
      (e) => e.message,
      'message',
      'rename failed',
    ),
  );

  test('failed swap puts the old database back and rethrows', () async {
    writeFiles(_oldFiles);

    await expectLater(seedWithFailingRename('.sqlite'), throwsRenameFailed);

    expect(readFiles(), _oldFiles);
  });

  for (final failsAt in ['.preRestore-journal', '.preRestore']) {
    test('a failed move to $failsAt restores all files', () async {
      writeFiles(_oldFiles);

      await expectLater(seedWithFailingRename(failsAt), throwsRenameFailed);

      expect(readFiles(), _oldFiles);
    });
  }

  // The five renames of a restore: main file, three side files, swap.
  for (var done = 0; done < 5; done++) {
    test('a stop after $done renames keeps the old database', () async {
      writeFiles(_oldFiles);
      final stopped = Completer<void>();
      var renames = 0;
      unawaited(
        seedRestoredDatabase(
          data: Uint8List.fromList([1, 2, 3]),
          directoryPath: tempDir.path,
          name: 'testdb',
          rename: (file, newPath) {
            if (renames++ < done) return file.rename(newPath);
            // The app stops here: this rename never happens or returns.
            stopped.complete();
            return Completer<File>().future;
          },
        ),
      );
      await stopped.future;

      await recoverInterruptedRestore(
        directoryPath: tempDir.path,
        name: 'testdb',
      );

      expect(readFiles(), _oldFiles);
    });
  }

  test('an interrupted restore is recovered on the next open', () async {
    writeFiles({
      'testdb.sqlite.preRestore': 'old-live',
      'testdb.sqlite.preRestore-journal': 'old-journal',
    });

    await recoverInterruptedRestore(
      directoryPath: tempDir.path,
      name: 'testdb',
    );

    expect(readFiles(), {
      'testdb.sqlite': 'old-live',
      'testdb.sqlite-journal': 'old-journal',
    });
  });

  test('an interrupted recovery is finished on the next open', () async {
    writeFiles({
      'testdb.sqlite-wal': 'old-wal',
      'testdb.sqlite.preRestore': 'old-live',
      'testdb.sqlite.preRestore-shm': 'old-shm',
      'testdb.sqlite.preRestore-journal': 'old-journal',
    });

    await recoverInterruptedRestore(
      directoryPath: tempDir.path,
      name: 'testdb',
    );

    expect(readFiles(), _oldFiles);
  });

  test('a failed recovery keeps the old copy and does not open', () async {
    writeFiles({'testdb.sqlite.preRestore-journal': 'old-journal'});
    File(
      '${tempDir.path}/testdb.sqlite.preRestore',
    ).writeAsBytesSync(await databaseBytes(42));
    // A directory at the live journal path makes the move back fail.
    final blocker = Directory('${tempDir.path}/testdb.sqlite-journal/x')
      ..createSync(recursive: true);

    await expectLater(openAndRead(), throwsA(isA<FileSystemException>()));

    // An empty database at the live name would make the next open delete the
    // old copy, so nothing may be created.
    expect(File('${tempDir.path}/testdb.sqlite').existsSync(), isFalse);
    blocker.parent.deleteSync(recursive: true);
    File('${tempDir.path}/testdb.sqlite.preRestore-journal').deleteSync();
    expect(await openAndRead(), equals([{'id': 42}]));
  });

  test('leftovers after a finished swap are removed', () async {
    writeFiles({
      'testdb.sqlite': 'new-live',
      'testdb.sqlite.preRestore': 'old-live',
      'testdb.sqlite.preRestore-journal': 'old-journal',
      'testdb.sqlite.restored': 'temp',
    });

    await recoverInterruptedRestore(
      directoryPath: tempDir.path,
      name: 'testdb',
    );

    expect(readFiles(), {'testdb.sqlite': 'new-live'});
  });

  test('a leftover journal copy never pairs with a newer old copy', () async {
    writeFiles({
      'testdb.sqlite': 'old-live',
      'testdb.sqlite.preRestore-journal': 'journal of an earlier restore',
    });

    await expectLater(seedWithFailingRename('.sqlite'), throwsRenameFailed);

    expect(readFiles(), {'testdb.sqlite': 'old-live'});
  });

  test('queryExecutor opens the seeded file and reads restored rows', () async {
    final rows = await openAndRead(restoredDb: await databaseBytes(42));

    expect(rows, equals([{'id': 42}]));
  });

  test('queryExecutor recovers without a pending restore', () async {
    File(
      '${tempDir.path}/testdb.sqlite.preRestore',
    ).writeAsBytesSync(await databaseBytes(42));

    expect(await openAndRead(), equals([{'id': 42}]));
  });

  test('queryExecutor recovers before a pending restore', () async {
    File(
      '${tempDir.path}/testdb.sqlite.preRestore',
    ).writeAsBytesSync(await databaseBytes(41));

    final rows = await openAndRead(restoredDb: await databaseBytes(42));

    expect(rows, equals([{'id': 42}]));
    expect(tempDir.listSync().map((e) => e.uri.pathSegments.last), [
      'testdb.sqlite',
    ]);
  });

  test('queryExecutor opens when a leftover cannot be deleted', () async {
    File(
      '${tempDir.path}/testdb.sqlite',
    ).writeAsBytesSync(await databaseBytes(42));
    final leftover = _MockFile();
    when(() => leftover.path).thenReturn(
      '${tempDir.path}/testdb.sqlite.preRestore',
    );
    when(leftover.exists).thenAnswer((_) async => true);
    when(
      leftover.delete,
    ).thenThrow(const FileSystemException('delete failed'));

    final rows = await IOOverrides.runZoned(
      openAndRead,
      createFile: (path) => path.endsWith('.preRestore')
          ? leftover
          : Zone.root.run(() => File(path)),
    );

    expect(rows, equals([{'id': 42}]));
    verify(leftover.delete).called(1);
  });

  test('recovery does nothing when the directory does not exist', () async {
    await recoverInterruptedRestore(
      directoryPath: '${tempDir.path}/missing',
      name: 'testdb',
    );

    expect(tempDir.listSync(), isEmpty);
  });
}

class _RawUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {
  }
}
