// Tests for the storage use cases that let ui_more reach Drift through
// domain_manga instead of importing AppDatabase/FileDao directly (#222):
// backup, restore, image-directory size, image sync and image clear delegation.
//
// Run with: fvm flutter test test/use_case/storage/storage_use_cases_test.dart
import 'dart:async';
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/exception/restore_running_exception.dart';
import 'package:domain_manga/src/use_case/storage/backup_database_use_case.dart';
import 'package:domain_manga/src/use_case/storage/clear_image_storage_use_case.dart';
import 'package:domain_manga/src/use_case/storage/get_image_storage_size_use_case.dart';
import 'package:domain_manga/src/use_case/storage/restore_database_use_case.dart';
import 'package:domain_manga/src/use_case/storage/sync_image_storage_use_case.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAppDatabase extends Mock implements AppDatabase {}

class _MockFileDao extends Mock implements FileDao {}

void main() {
  late _MockAppDatabase database;
  late _MockFileDao fileDao;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  setUp(() {
    database = _MockAppDatabase();
    fileDao = _MockFileDao();
  });

  group('BackupDatabaseUseCase', () {
    test('backup returns the database dump', () async {
      when(
        () => database.backup(),
      ).thenAnswer((_) async => Uint8List.fromList([1, 2]));

      final result = await BackupDatabaseUseCase(database: database).execute();

      expect(result, [1, 2]);
    });
  });

  group('RestoreDatabaseUseCase', () {
    test('restore forwards the bytes', () async {
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) async {});
      final bytes = Uint8List.fromList([3, 4]);

      await RestoreDatabaseUseCase(database: database).execute(data: bytes);

      verify(() => database.restore(data: bytes)).called(1);
    });

    test('restore propagates failures', () async {
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) async => throw Exception('restore failed'));

      expect(
        RestoreDatabaseUseCase(database: database).execute(data: Uint8List(0)),
        throwsA(isA<Exception>()),
      );
    });

    test('a second restore is refused until the first one fails (#296)',
        () async {
      final first = Completer<void>();
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) => first.future);
      final useCase = RestoreDatabaseUseCase(database: database);
      final running = useCase.execute(data: Uint8List(1));

      await expectLater(
        useCase.execute(data: Uint8List(2)),
        throwsA(isA<RestoreRunningException>()),
      );
      verify(() => database.restore(data: any(named: 'data'))).called(1);

      first.completeError(Exception('restore failed'));
      await expectLater(running, throwsA(isNot(isA<RestoreRunningException>())));
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) async {});
      await useCase.execute(data: Uint8List(3));

      // The app has to restart now; a restore before that is refused too.
      await expectLater(
        useCase.execute(data: Uint8List(4)),
        throwsA(isA<RestoreRunningException>()),
      );
    });
  });

  group('GetImageStorageSizeUseCase', () {
    test('size sums the image directory', () async {
      final fileSystem = MemoryFileSystem();
      final directory = fileSystem.directory('/images')
        ..createSync()
        ..childFile('a').writeAsBytesSync([1, 2, 3])
        ..childFile('b').writeAsBytesSync([1, 2, 3, 4, 5]);
      when(() => fileDao.directory()).thenAnswer((_) async => directory);

      final size = await GetImageStorageSizeUseCase(fileDao: fileDao).execute();

      expect(size, 8);
    });
  });

  group('SyncImageStorageUseCase', () {
    test('sync delegates to FileDao.sync', () async {
      when(() => fileDao.sync()).thenAnswer((_) async {});

      await SyncImageStorageUseCase(fileDao: fileDao).execute();

      verify(() => fileDao.sync()).called(1);
    });
  });

  group('ClearImageStorageUseCase', () {
    test('clear delegates to FileDao.clear', () async {
      when(() => fileDao.clear()).thenAnswer((_) async {});

      await ClearImageStorageUseCase(fileDao: fileDao).execute();

      verify(() => fileDao.clear()).called(1);
    });
  });
}
