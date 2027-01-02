import 'dart:async';

import 'package:core_storage/src/manager/custom_cache_manager/custom_cache_manager.dart';
import 'package:core_storage/src/manager/custom_cache_manager/custom_cache_store.dart';
import 'package:fake_async/fake_async.dart';
import 'package:file/file.dart' show File, FileSystemException;
import 'package:file/memory.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCacheInfoRepository extends Mock implements CacheInfoRepository {}

class _MockFile extends Mock implements File {}

class _MockFileSystem extends Mock implements FileSystem {}

/// Delegates flutter_cache_manager's [FileSystem] abstraction to an
/// in-memory [MemoryFileSystem] so tests never touch real disk.
class _MemoryFileSystem implements FileSystem {
  _MemoryFileSystem(this.fs);

  final MemoryFileSystem fs;

  @override
  Future<File> createFile(String name) async => fs.file(name);
}

class _FakeFileService implements FileService {
  @override
  int concurrentFetches = 10;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    throw UnimplementedError();
  }
}

class _FakeConfig implements Config {
  _FakeConfig({required this.repo, required this.fileSystem});

  @override
  final String cacheKey = 'test';

  @override
  final CacheInfoRepository repo;

  @override
  final FileSystem fileSystem;

  @override
  final int maxNrOfCacheObjects = 200;

  @override
  final Duration stalePeriod = const Duration(days: 30);

  @override
  final FileService fileService = _FakeFileService();
}

CacheObject _object({int? id, required String key}) {
  return CacheObject(
    'https://example.com/$key',
    key: key,
    relativePath: '$key.html',
    validTill: DateTime.now().add(const Duration(days: 7)),
    id: id,
    length: 12,
  );
}

void main() {
  late _MockCacheInfoRepository repo;
  late MemoryFileSystem fs;
  late _MemoryFileSystem fileSystem;

  setUpAll(() {
    registerFallbackValue(Duration.zero);
    registerFallbackValue(
      CacheObject(
        '',
        relativePath: '',
        validTill: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  });

  setUp(() {
    repo = _MockCacheInfoRepository();
    fs = MemoryFileSystem();
    fileSystem = _MemoryFileSystem(fs);
    when(() => repo.open()).thenAnswer((_) async => true);
    when(() => repo.close()).thenAnswer((_) async => true);
    when(() => repo.deleteAll(any())).thenAnswer((_) async => 0);
  });

  /// Stubs an empty lookup and the scheduled cleanup's two queries.
  void stubCleanup({
    List<CacheObject> overCapacity = const [],
    List<CacheObject> oldObjects = const [],
  }) {
    when(() => repo.get(any())).thenAnswer((_) async => null);
    when(
      () => repo.getObjectsOverCapacity(any()),
    ).thenAnswer((_) async => overCapacity);
    when(
      () => repo.getOldObjects(any()),
    ).thenAnswer((_) async => oldObjects);
  }

  group('CustomCacheStore', () {
    test('removeCachedFile deletes the file and index row', () async {
      final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem));
      final object = _object(id: 1, key: 'a');
      final file = fs.file('a.html')
        ..createSync(recursive: true)
        ..writeAsStringSync('data');

      await store.removeCachedFile(object);

      expect(file.existsSync(), isFalse);
      verify(() => repo.deleteAll([1])).called(1);
    });

    test('emptyCache deletes every file and index row', () async {
      final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem));
      final objects = [_object(id: 1, key: 'a'), _object(id: 2, key: 'b')];
      final files = [
        for (final object in objects)
          fs.file('${object.key}.html')
            ..createSync(recursive: true)
            ..writeAsStringSync('data'),
      ];
      when(() => repo.getAllObjects()).thenAnswer((_) async => objects);

      await store.emptyCache();

      for (final file in files) {
        expect(file.existsSync(), isFalse);
      }
      verify(() => repo.deleteAll([1, 2])).called(1);
    });

    test('scheduled cleanup deletes files of over-capacity objects', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        final file = fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        when(() => repo.get(any())).thenAnswer((_) async => null);
        when(
          () => repo.getObjectsOverCapacity(any()),
        ).thenAnswer((_) async => [object]);
        when(
          () => repo.getOldObjects(any()),
        ).thenAnswer((_) async => <CacheObject>[]);

        final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem))
          ..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();

        expect(file.existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('scheduled cleanup deletes files of stale objects', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        final file = fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        when(() => repo.get(any())).thenAnswer((_) async => null);
        when(
          () => repo.getObjectsOverCapacity(any()),
        ).thenAnswer((_) async => <CacheObject>[]);
        when(
          () => repo.getOldObjects(any()),
        ).thenAnswer((_) async => [object]);

        final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem))
          ..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();

        expect(file.existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('scheduled cleanup rescues before deleting', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        final file = fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        stubCleanup(overCapacity: [object]);
        final rescued = <String, bool>{};

        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
          rescueEvictedFile: (object, file) async {
            rescued[object.key] = file.existsSync();
          },
        )..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();

        expect(rescued, {'a': true});
        expect(file.existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('scheduled cleanup rescues a stale file before deleting', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        final file = fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        stubCleanup(oldObjects: [object]);
        final rescued = <String, bool>{};

        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
          rescueEvictedFile: (object, file) async {
            rescued[object.key] = file.existsSync();
          },
        )..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();

        expect(rescued, {'a': true});
        expect(file.existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('scheduled cleanup still deletes the file when the rescue fails', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        final file = fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        stubCleanup(overCapacity: [object]);
        var attempts = 0;

        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
          rescueEvictedFile: (object, file) async {
            attempts++;
            throw Exception('rescue boom');
          },
        )..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();

        expect(attempts, 1);
        expect(file.existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('emptyCache and removeCachedFile never rescue', () async {
      final rescued = <String>[];
      final store = CustomCacheStore(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
        rescueEvictedFile: (object, file) async => rescued.add(object.key),
      );
      final a = _object(id: 1, key: 'a');
      final b = _object(id: 2, key: 'b');
      fs.file('a.html').writeAsStringSync('data');
      fs.file('b.html').writeAsStringSync('data');
      when(() => repo.getAllObjects()).thenAnswer((_) async => [a]);

      await store.emptyCache();
      await store.removeCachedFile(b);

      expect(rescued, isEmpty);
      expect(fs.file('a.html').existsSync(), isFalse);
      expect(fs.file('b.html').existsSync(), isFalse);
    });

    group('with a failing lookup of one entry (#359)', () {
      late List<CacheObject> objects;
      late Completer<CacheObject?> row;

      setUp(() {
        objects = [_object(id: 1, key: 'a'), _object(id: 2, key: 'b')];
        for (final object in objects) {
          fs.file(object.relativePath).writeAsStringSync('data');
        }
        stubCleanup(overCapacity: objects);
        when(() => repo.getAllObjects()).thenAnswer((_) async => objects);
        // Created by the lookup, so that it is in the zone of the fake clock.
        when(
          () => repo.get('a'),
        ).thenAnswer((_) => (row = Completer()).future);
      });

      void expectAllRemoved() {
        for (final object in objects) {
          expect(fs.file(object.relativePath).existsSync(), isFalse);
        }
        verify(() => repo.deleteAll([1, 2])).called(1);
      }

      test('emptyCache deletes every file and index row', () async {
        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
        );
        final lookup = expectLater(
          store.retrieveCacheData('a'),
          throwsException,
        );

        final clear = store.emptyCache();
        await pumpEventQueue();
        row.completeError(Exception('repo boom'));
        await clear;

        await lookup;
        expectAllRemoved();
        await store.dispose();
      });

      test('the scheduled cleanup deletes every file and index row', () {
        fakeAsync((async) {
          final store = CustomCacheStore(
            _FakeConfig(repo: repo, fileSystem: fileSystem),
          )..cleanupRunMinInterval = Duration.zero;

          store.retrieveCacheData('other');
          async.flushMicrotasks();
          expectLater(store.retrieveCacheData('a'), throwsException);
          async.flushTimers();
          row.completeError(Exception('repo boom'));
          async.flushTimers();

          expectAllRemoved();
        });
      });
    });

    group('with a slow rescue (#359)', () {
      late List<CacheObject> objects;
      late Map<String, Completer<void>> rescues;
      late CustomCacheStore store;

      setUp(() {
        objects = [
          for (final (i, key) in ['a', 'b', 'c'].indexed)
            _object(id: i + 1, key: key),
        ];
        for (final object in objects) {
          fs.file(object.relativePath).writeAsStringSync('data');
        }
        rescues = {};
        stubCleanup(
          overCapacity: objects.take(2).toList(),
          oldObjects: objects.skip(2).toList(),
        );
        when(() => repo.getAllObjects()).thenAnswer((_) async => objects);
      });

      /// Creates the store in the zone of [async] and runs its cleanup until
      /// the rescue of the first file waits.
      void startCleanup(FakeAsync async) {
        store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
          rescueEvictedFile: (object, file) {
            return (rescues[object.key] = Completer()).future;
          },
        )..cleanupRunMinInterval = Duration.zero;
        store.retrieveCacheData('other');
        async.flushTimers();
      }

      test('the cleanup handles one file at a time', () {
        fakeAsync((async) {
          startCleanup(async);

          for (final keys in ['a', 'ab', 'abc']) {
            expect(rescues.keys.join(), keys);
            rescues.values.last.complete();
            async.flushMicrotasks();
          }

          expect(rescues, hasLength(3));
          verify(() => repo.deleteAll([1, 2, 3])).called(1);
        });
      });

      test('emptyCache stops the cleanup after its current file', () {
        fakeAsync((async) {
          startCleanup(async);
          var cleared = false;

          store.emptyCache().then((_) => cleared = true);
          async.flushMicrotasks();
          verifyNever(() => repo.getAllObjects());
          expect(cleared, isFalse);

          rescues['a']!.complete();
          async.flushMicrotasks();

          expect(cleared, isTrue);
          expect(rescues.keys, ['a']);
          for (final object in objects) {
            expect(fs.file(object.relativePath).existsSync(), isFalse);
          }
          verifyInOrder([
            () => repo.deleteAll([1]),
            () => repo.getAllObjects(),
            () => repo.deleteAll([1, 2, 3]),
          ]);
        });
      });

      test('a cleanup after emptyCache works again', () {
        fakeAsync((async) {
          startCleanup(async);
          store.emptyCache();
          rescues['a']!.complete();
          async.flushMicrotasks();

          fs.file('a.html').writeAsStringSync('data');
          rescues.clear();
          store.retrieveCacheData('other');
          async.flushTimers();

          expect(rescues.keys, ['a']);
        });
      });
    });

    test('dispose waits for a running emptyCache (#359)', () async {
      final objects = Completer<List<CacheObject>>();
      when(() => repo.getAllObjects()).thenAnswer((_) => objects.future);
      final store = CustomCacheStore(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
      );

      final clear = store.emptyCache();
      final dispose = store.dispose();
      await pumpEventQueue();
      verifyNever(() => repo.close());

      objects.complete([]);
      await Future.wait([clear, dispose]);
      verifyInOrder([() => repo.deleteAll([]), () => repo.close()]);
    });

    test('a failed emptyCache reports its error once (#359)', () async {
      when(
        () => repo.getAllObjects(),
      ).thenAnswer((_) async => throw Exception('repo boom'));
      final store = CustomCacheStore(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
      );

      await expectLater(store.emptyCache(), throwsException);
      when(() => repo.getAllObjects()).thenAnswer((_) async => []);
      await store.emptyCache();
      await store.dispose();

      verify(() => repo.close()).called(1);
    });

    test('an object without id is removed without throwing', () async {
      final store = CustomCacheStore(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
      );
      fs.file('a.html').writeAsStringSync('data');

      await store.removeCachedFile(_object(key: 'a'));

      expect(fs.file('a.html').existsSync(), isFalse);
      verify(() => repo.deleteAll([])).called(1);
    });

    test('remove during a pending lookup leaves no memory entry', () async {
      final object = _object(id: 1, key: 'a');
      fs.file('a.html').writeAsStringSync('data');
      final row = Completer<CacheObject?>();
      when(() => repo.get(any())).thenAnswer((_) => row.future);
      when(() => repo.updateOrInsert(any())).thenAnswer((_) async => object);
      final store = CustomCacheStore(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
      );

      final lookup = store.retrieveCacheData('a');
      final removal = store.removeCachedFile(object);
      await pumpEventQueue();
      row.complete(object);
      await Future.wait([lookup, removal]);

      expect(store.memoryCacheContainsKey('a'), isFalse);
      expect(fs.file('a.html').existsSync(), isFalse);

      await store.dispose();
    });

    test(
      'a FileSystemException during deletion is swallowed and rows are still removed',
      () async {
        final mockFile = _MockFile();
        final mockFs = _MockFileSystem();
        final object = _object(id: 1, key: 'a');
        when(
          () => mockFs.createFile(any()),
        ).thenAnswer((_) async => mockFile);
        when(() => mockFile.exists()).thenAnswer((_) async => true);
        when(() => mockFile.delete()).thenThrow(const FileSystemException('boom'));

        final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: mockFs));

        await store.removeCachedFile(object);

        verify(() => mockFile.delete()).called(1);
        verify(() => repo.deleteAll([1])).called(1);

        await store.dispose();
      },
    );

    test('retrieveCacheData completes with the lookup error and retries cleanly', () async {
      when(
        () => repo.get(any()),
      ).thenAnswer((_) async => throw Exception('repo boom'));

      final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem));

      // The raw Completer + .then this replaces never completed on error:
      // _futureCache['a'] stayed forever and every later lookup hung.
      await expectLater(
        store.retrieveCacheData('a'),
        throwsA(isA<Exception>()),
      );

      // A retry must go back to the repository — proving the failed entry
      // was removed from _futureCache.
      final object = _object(id: 1, key: 'a');
      fs.file('a.html').createSync(recursive: true);
      when(() => repo.get(any())).thenAnswer((_) async => object);
      when(() => repo.updateOrInsert(any())).thenAnswer((_) async => object);

      expect(await store.retrieveCacheData('a'), same(object));

      await store.dispose();
    });

    test('dispose cancels the pending scheduled cleanup', () {
      fakeAsync((async) {
        when(() => repo.get(any())).thenAnswer((_) async => null);
        when(
          () => repo.getObjectsOverCapacity(any()),
        ).thenAnswer((_) async => <CacheObject>[]);
        when(
          () => repo.getOldObjects(any()),
        ).thenAnswer((_) async => <CacheObject>[]);

        final store = CustomCacheStore(_FakeConfig(repo: repo, fileSystem: fileSystem))
          ..cleanupRunMinInterval = const Duration(minutes: 1);

        // Arms the cleanup timer (retrieveCacheData -> _scheduleCleanup)
        // and settles the lookup without firing the 1-minute timer.
        store.retrieveCacheData('a');
        async.flushMicrotasks();

        store.dispose();
        async.flushMicrotasks();

        // Pre-fix, the dangling timer fired _cleanupCache against the
        // closed repository here; it must never run.
        async.flushTimers();

        verifyNever(() => repo.getObjectsOverCapacity(any()));
        verifyNever(() => repo.getOldObjects(any()));
      });
    },
    );

    test('dispose waits for a running cleanup', () {
      fakeAsync((async) {
        final overCapacity = Completer<List<CacheObject>>();
        stubCleanup();
        when(
          () => repo.getObjectsOverCapacity(any()),
        ).thenAnswer((_) => overCapacity.future);
        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
        )..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();
        verify(() => repo.getObjectsOverCapacity(any())).called(1);

        store.dispose();
        async.flushMicrotasks();
        verifyNever(() => repo.close());

        overCapacity.complete([]);
        async.flushMicrotasks();
        verifyInOrder([
          () => repo.deleteAll(any()),
          () => repo.close(),
        ]);
      });
    });

    test('dispose closes the repository after a failed cleanup', () {
      fakeAsync((async) {
        stubCleanup();
        when(
          () => repo.getObjectsOverCapacity(any()),
        ).thenAnswer((_) async => throw Exception('repo boom'));
        final store = CustomCacheStore(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
        )..cleanupRunMinInterval = Duration.zero;

        store.retrieveCacheData('a');
        async.flushTimers();
        store.dispose();
        async.flushMicrotasks();

        verify(() => repo.close()).called(1);
      });
    });

    for (final fileExists in [true, false]) {
      test('a lookup finishing after dispose starts no cleanup and writes '
          'nothing (file exists: $fileExists)', () {
        fakeAsync((async) {
          final object = _object(id: 1, key: 'a');
          if (fileExists) fs.file('a.html').writeAsStringSync('data');
          final row = Completer<CacheObject?>();
          stubCleanup();
          when(() => repo.get(any())).thenAnswer((_) => row.future);
          when(
            () => repo.updateOrInsert(any()),
          ).thenAnswer((_) async => object);
          when(() => repo.delete(any())).thenAnswer((_) async => 1);
          final store = CustomCacheStore(
            _FakeConfig(repo: repo, fileSystem: fileSystem),
          )..cleanupRunMinInterval = Duration.zero;

          CacheObject? found;
          store.retrieveCacheData('a').then((value) => found = value);
          async.flushMicrotasks();
          store.dispose();
          async.flushMicrotasks();
          row.complete(object);
          async.flushTimers();

          expect(found, fileExists ? same(object) : null);
          verifyNever(() => repo.updateOrInsert(any()));
          verifyNever(() => repo.delete(any()));
          verifyNever(() => repo.getObjectsOverCapacity(any()));
        });
      });
    }
  });

  group('CustomCacheManager', () {
    test('threads rescueEvictedFile to the store', () {
      fakeAsync((async) {
        final object = _object(id: 1, key: 'a');
        fs.file('a.html')
          ..createSync(recursive: true)
          ..writeAsStringSync('data');
        final rescued = <String>[];
        stubCleanup(overCapacity: [object]);

        final manager = CustomCacheManager(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
          rescueEvictedFile: (object, file) async {
            rescued.add(object.key);
          },
        );

        manager.getFileFromCache('a');
        async.flushTimers();

        expect(rescued, ['a']);
        expect(fs.file('a.html').existsSync(), isFalse);
        verify(() => repo.deleteAll([1])).called(1);
      });
    });

    test('dispose closes the repository once', () async {
      final manager = CustomCacheManager(
        _FakeConfig(repo: repo, fileSystem: fileSystem),
      );

      await manager.dispose();

      verify(() => repo.close()).called(1);
    });

    test('dispose cancels the scheduled cleanup', () {
      fakeAsync((async) {
        stubCleanup();
        final manager = CustomCacheManager(
          _FakeConfig(repo: repo, fileSystem: fileSystem),
        );

        manager.getFileFromCache('a');
        async.flushMicrotasks();
        expect(async.pendingTimers, hasLength(1));

        manager.dispose();
        async.flushTimers();

        verifyNever(() => repo.getObjectsOverCapacity(any()));
      });
    });
  });
}
