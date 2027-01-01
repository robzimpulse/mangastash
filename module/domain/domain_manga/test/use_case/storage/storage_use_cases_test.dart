// Tests for the storage use cases that let ui_more reach Drift through
// domain_manga instead of importing AppDatabase/FileDao directly (#222):
// backup, restore, image-directory size, image sync and image clear delegation.
// Also: a restore asks for one image check at the next start (#321), which
// first empties the cached lists (#356).
//
// Run with: fvm flutter test test/use_case/storage/storage_use_cases_test.dart
import 'dart:async';
import 'dart:typed_data';

import 'package:core_analytics/core_analytics.dart' as analytics;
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

class _MockSearchMangaCacheManager extends Mock
    implements SearchMangaCacheManager {}

class _MockSearchChapterCacheManager extends Mock
    implements SearchChapterCacheManager {}

class _MockLogBox extends Mock implements analytics.LogBox {}

class _FakeStorage extends Fake implements SharedPreferencesAsync {
  final Map<String, Object> values = {};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

const _pendingKey = 'image_storage_check_pending';

void main() {
  late _MockAppDatabase database;
  late _MockFileDao fileDao;
  late _FakeStorage storage;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  setUp(() {
    database = _MockAppDatabase();
    fileDao = _MockFileDao();
    storage = _FakeStorage();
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

      await RestoreDatabaseUseCase(database: database, storage: storage).execute(data: bytes);

      verify(() => database.restore(data: bytes)).called(1);
    });

    test('a restore asks for a check before it changes the database (#321)',
        () async {
      Object? pending;
      when(() => database.restore(data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        pending = storage.values[_pendingKey];
      });

      await RestoreDatabaseUseCase(
        database: database,
        storage: storage,
      ).execute(data: Uint8List(1));

      expect(pending, isTrue);
    });

    test('a mark used up by another tab is set again (#321)', () async {
      when(() => database.restore(data: any(named: 'data'))).thenAnswer((
        _,
      ) async {
        storage.values.remove(_pendingKey);
      });

      await RestoreDatabaseUseCase(
        database: database,
        storage: storage,
      ).execute(data: Uint8List(1));

      expect(storage.values[_pendingKey], isTrue);
    });

    test('restore propagates failures', () async {
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) async => throw Exception('restore failed'));

      expect(
        RestoreDatabaseUseCase(database: database, storage: storage).execute(data: Uint8List(0)),
        throwsA(isA<Exception>()),
      );
    });

    test('a second restore is refused until the first one fails (#296)',
        () async {
      final first = Completer<void>();
      when(
        () => database.restore(data: any(named: 'data')),
      ).thenAnswer((_) => first.future);
      final useCase = RestoreDatabaseUseCase(database: database, storage: storage);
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
    late analytics.MemoryStorage logs;
    late _MockSearchMangaCacheManager mangaCache;
    late _MockSearchChapterCacheManager chapterCache;
    late SyncImageStorageUseCase useCase;

    setUp(() {
      logs = analytics.MemoryStorage();
      final logBox = _MockLogBox();
      when(
        () => logBox.storage,
      ).thenReturn(analytics.Storage(liveDataStorage: logs));
      mangaCache = _MockSearchMangaCacheManager();
      when(() => mangaCache.emptyCache()).thenAnswer((_) async {});
      chapterCache = _MockSearchChapterCacheManager();
      when(() => chapterCache.emptyCache()).thenAnswer((_) async {});
      useCase = SyncImageStorageUseCase(
        fileDao: fileDao,
        searchMangaCacheManager: mangaCache,
        searchChapterCacheManager: chapterCache,
        storage: storage,
        log: logBox,
      );
    });

    test('sync delegates to FileDao.sync', () async {
      when(() => fileDao.sync()).thenAnswer((_) async {});

      await useCase.execute();

      verify(() => fileDao.sync()).called(1);
      verifyNever(() => mangaCache.emptyCache());
      verifyNever(() => chapterCache.emptyCache());
    });

    test('the check runs once after a restore (#321)', () async {
      when(() => fileDao.sync()).thenAnswer((_) async {});
      storage.values[_pendingKey] = true;

      await useCase.executeAfterRestore();
      await useCase.executeAfterRestore();

      verify(() => fileDao.sync()).called(1);
      expect(storage.values, isEmpty);
    });

    test('no restore, no check (#321)', () async {
      await useCase.executeAfterRestore();

      verifyNever(() => fileDao.sync());
      verifyNever(() => mangaCache.emptyCache());
      verifyNever(() => chapterCache.emptyCache());
    });

    // The lists hold row ids of the old database.
    test('a restore empties the cached lists once, first of all (#356)',
        () async {
      when(() => fileDao.sync()).thenAnswer((_) async {});
      storage.values[_pendingKey] = true;

      await useCase.executeAfterRestore();
      await useCase.executeAfterRestore();

      verifyInOrder([
        () => mangaCache.emptyCache(),
        () => chapterCache.emptyCache(),
        () => fileDao.sync(),
      ]);
      verifyNoMoreInteractions(mangaCache);
      verifyNoMoreInteractions(chapterCache);
    });

    test('a list that stays is logged and emptied at the next start (#356)',
        () async {
      when(() => fileDao.sync()).thenAnswer((_) async {});
      when(
        () => chapterCache.emptyCache(),
      ).thenAnswer((_) async => throw StateError('disk'));
      storage.values[_pendingKey] = true;

      await useCase.executeAfterRestore();

      expect(storage.values[_pendingKey], isTrue);
      expect(
        logs.data.whereType<analytics.LogEntryModel>().map((e) => e.message),
        contains('Failed to check the stored data after a restore'),
      );
    });

    test('a failed check is logged and runs again at the next start (#321)',
        () async {
      when(
        () => fileDao.sync(),
      ).thenAnswer((_) async => throw StateError('disk'));
      storage.values[_pendingKey] = true;

      await useCase.executeAfterRestore();

      expect(storage.values[_pendingKey], isTrue);
      expect(
        logs.data.whereType<analytics.LogEntryModel>().map((e) => e.message),
        contains('Failed to check the stored data after a restore'),
      );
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
