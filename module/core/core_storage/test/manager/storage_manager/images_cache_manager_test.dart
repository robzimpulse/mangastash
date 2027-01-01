// Unit tests for ImagesCacheManager's app-database lookup (issue #131):
// an empty database result is a clean miss (null), not an exception thrown
// by `results.first` — the old exception-as-control-flow pattern logged a
// full error + stack trace on every cache miss before falling to network.
//
// Also pins issue #207: the image cache's own config guards its file service
// against HTML bodies (bot challenge / Cloudflare pages), whatever service
// the registrar hands it.
//
// Run with: fvm flutter test test/manager/storage_manager/images_cache_manager_test.dart
import 'dart:convert' show base64;
import 'dart:typed_data';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart'
    show
        Dio,
        DioException,
        HeadlessWebviewUseCase,
        HttpClientAdapter,
        HttpStatusException,
        RateLimitException,
        RequestOptions,
        ResponseBody;
import 'package:core_storage/src/manager/storage_manager/file_service/custom_file_service.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/image_base64_get_response.dart';
import 'package:core_storage/src/manager/storage_manager/images_cache_manager.dart';
import 'package:file/file.dart' show Directory, File, FileSystemException;
import 'package:file/memory.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';

class _MockFileDao extends Mock implements FileDao {}

class _MockFileService extends Mock implements CustomFileService {}

class _MockLogBox extends Mock implements LogBox {}

class _MockFile extends Mock implements File {}

class _MockCacheInfoRepository extends Mock implements CacheInfoRepository {}

class _MockHeadlessWebviewUseCase extends Mock
    implements HeadlessWebviewUseCase {}

/// Serves every request as a `200 text/html` page, like a bot challenge.
class _HtmlAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody(
      Stream.value(Uint8List.fromList('<html></html>'.codeUnits)),
      200,
      headers: {
        'content-type': ['text/html; charset=UTF-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Delegates flutter_cache_manager's [FileSystem] to an in-memory
/// implementation so the manager never touches the platform temp
/// directory (see the `fileSystem` parameter on [ImagesCacheManager]).
class _MemoryFileSystem implements FileSystem {
  final MemoryFileSystem fs = MemoryFileSystem();

  @override
  Future<File> createFile(String name) async => fs.file(name);
}

/// Map-backed [CacheInfoRepository] so cache lookups work offline in tests.
class _MemoryCacheInfoRepository implements CacheInfoRepository {
  final Map<String, CacheObject> _objects = {};
  int _nextId = 1;

  CacheObject _store(CacheObject object, {required bool setTouchedToNow}) {
    final stored = CacheObject(
      object.url,
      key: object.key,
      id: object.id ?? _nextId++,
      relativePath: object.relativePath,
      validTill: object.validTill,
      eTag: object.eTag,
      length: object.length,
      touched: setTouchedToNow ? DateTime.now() : object.touched,
    );
    _objects[stored.key] = stored;
    return stored;
  }

  @override
  Future<bool> exists() async => true;

  @override
  Future<bool> open() async => true;

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) async {
    final existing = _objects[cacheObject.key];
    if (existing == null) return insert(cacheObject);
    return update(cacheObject);
  }

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async =>
      _store(cacheObject, setTouchedToNow: setTouchedToNow);

  @override
  Future<CacheObject?> get(String key) async => _objects[key];

  @override
  Future<int> delete(int id) async => deleteAll([id]);

  @override
  Future<int> deleteAll(Iterable<int> ids) async {
    final target = ids.toSet();
    final before = _objects.length;
    _objects.removeWhere((_, value) => target.contains(value.id));
    return before - _objects.length;
  }

  @override
  Future<int> update(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    final existing = _objects[cacheObject.key];
    if (existing == null) return 0;
    _store(cacheObject, setTouchedToNow: setTouchedToNow);
    return 1;
  }

  @override
  Future<List<CacheObject>> getAllObjects() async => _objects.values.toList();

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async =>
      _objects.values.toList();

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) async => [];

  @override
  Future<bool> close() async => true;

  @override
  Future<void> deleteDataFile() async => _objects.clear();
}

/// A database executor whose storage directory is an in-memory folder.
class _StorageExecutor extends MemoryExecutor {
  final Directory _root;

  const _StorageExecutor(this._root);

  @override
  Future<Directory> databaseDirectory() async => _root;
}

/// A file whose writes fail, like a full disk.
class _FullFile extends Mock implements File {}

/// A storage folder that hands out files that cannot be written.
class _FullDirectory extends Mock implements Directory {}

/// A [FileDao] whose storage folder is [folder] instead of the database root.
class _FolderFileDao extends FileDao {
  final Directory folder;

  _FolderFileDao(super.db, this.folder);

  @override
  Future<Directory> directory() async => folder;
}

/// Serves PNG bytes and counts how often the network was used.
class _PngFileService extends _MockFileService {
  int calls = 0;

  _PngFileService() {
    when(() => withRejectHtml()).thenReturn(this);
    when(() => concurrentFetches).thenReturn(50);
    when(() => get(any(), headers: any(named: 'headers'))).thenAnswer(
      (_) async {
        calls++;
        return ImageBase64GetResponse(
          imageBase64: 'data:image/png;base64,$_pngBase64',
        );
      },
    );
  }
}

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  const url = 'https://uploads.mangadex.org/a.jpg';

  late _MockFileDao fileDao;
  late _MockCacheInfoRepository repo;
  late ImagesCacheManager manager;

  setUp(() {
    fileDao = _MockFileDao();
    // CustomCacheStore opens the repository eagerly in its constructor;
    // a stubbed open keeps that off the platform channels.
    repo = _MockCacheInfoRepository();
    when(() => repo.open()).thenAnswer((_) async => true);
    when(() => repo.close()).thenAnswer((_) async => true);
    final fileService = _MockFileService();
    when(() => fileService.withRejectHtml()).thenReturn(fileService);
    manager = ImagesCacheManager(
      fileService: fileService,
      fileDao: fileDao,
      logBox: _MockLogBox(),
      fileSystem: _MemoryFileSystem(),
      repo: repo,
    );
  });

  group('getFromDatabase (#131)', () {
    test('returns null on a clean miss instead of throwing', () async {
      // No persisted row for the URL: the lookup must resolve to null so
      // callers can fall back to the cache without an error log.
      when(() => fileDao.search(webUrls: [url])).thenAnswer((_) async => []);

      final result = await manager.getFromDatabase(url: url);

      expect(result, isNull);
    });

    test('returns the persisted file on a hit', () async {
      final row = FileDrift(
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        id: 'file-1',
        webUrl: url,
        relativePath: 'a.jpg',
      );
      final file = _MockFile();
      when(() => fileDao.search(webUrls: [url])).thenAnswer((_) async => [row]);
      when(() => fileDao.file(row)).thenAnswer((_) async => file);

      final result = await manager.getFromDatabase(url: url);

      expect(result, same(file));
    });
  });

  test('waiting files of one source leave room for others (#332)', () {
    final config = ImagesCacheManager.buildConfig(
      fileService: CustomFileService(
        dio: Dio.new,
        headlessWebviewUseCase: _MockHeadlessWebviewUseCase.new,
      ),
      fileSystem: _MemoryFileSystem(),
      repo: repo,
    );

    expect(config.fileService.concurrentFetches, 50);
  });

  group('HTML guard (#207)', () {
    test('config falls back to webview for text/html even when the '
        'given file service does not reject HTML', () async {
      final dio = Dio()..httpClientAdapter = _HtmlAdapter();
      final webview = _MockHeadlessWebviewUseCase();
      when(
        () => webview.image(any(), headers: any(named: 'headers')),
      ).thenAnswer(
        (_) async =>
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );

      // Not a MangaDex address: those never use the webview (#205).
      const url = 'https://asurascans.com/a.jpg';
      final config = ImagesCacheManager.buildConfig(
        fileService: CustomFileService(
          dio: () => dio,
          headlessWebviewUseCase: () => webview,
        ),
        fileSystem: _MemoryFileSystem(),
        repo: repo,
      );

      final response = await config.fileService.get(url);

      expect(response, isA<ImageBase64GetResponse>());
      verify(
        () => webview.image(url, headers: any(named: 'headers')),
      ).called(1);
    });
  });

  group('image storage (#321)', () {
    const url = 'https://example.com/page.png';
    late MemoryFileSystem storageFs;
    late Directory root;
    late AppDatabase db;
    late FileDao fileDao;
    late _PngFileService service;
    late _MemoryCacheInfoRepository storageRepo;
    late ImagesCacheManager storageManager;

    Future<List<FileDrift>> rows() => fileDao.search(webUrls: [url]);

    setUp(() async {
      storageFs = MemoryFileSystem();
      root = await storageFs.directory('/data').create(recursive: true);
      db = AppDatabase(executor: _StorageExecutor(root));
      fileDao = FileDao(db);
      service = _PngFileService();
      storageRepo = _MemoryCacheInfoRepository();
      final logBox = _MockLogBox();
      when(() => logBox.storage).thenReturn(
        Storage(liveDataStorage: MemoryStorage()),
      );
      storageManager = ImagesCacheManager(
        fileService: service,
        fileDao: fileDao,
        logBox: logBox,
        fileSystem: _MemoryFileSystem(),
        repo: storageRepo,
      );
    });

    tearDown(() async {
      await storageManager.dispose();
      await db.close();
    });

    test('save stores the page and drops the cache copy', () async {
      await storageManager.save(url);

      final stored = await rows();
      expect(stored, hasLength(1));
      expect(
        await (await fileDao.file(stored.single)).readAsBytes(),
        base64.decode(_pngBase64),
      );
      expect(await storageManager.getFileFromCache(url), isNull);
      expect(service.calls, 1);
    });

    test('save takes a cached page without a request', () async {
      await storageManager.getSingleFile(url);

      await storageManager.save(url);

      expect(service.calls, 1);
      expect(await rows(), hasLength(1));
    });

    test('save does nothing for a stored page', () async {
      await storageManager.save(url);
      await storageManager.save(url);

      expect(await rows(), hasLength(1));
      expect(service.calls, 1);
    });

    test('save stores the page again when its file is gone', () async {
      await storageManager.save(url);
      final row = (await rows()).single;
      await (await fileDao.file(row)).delete();

      await storageManager.save(url);

      final stored = await rows();
      expect(stored, hasLength(1));
      expect(await (await fileDao.file(stored.single)).exists(), isTrue);
    });

    test('a failed copy leaves no row and no half file', () async {
      final failingFile = _FullFile();
      when(() => failingFile.ext).thenReturn(null);
      when(
        () => failingFile.create(recursive: any(named: 'recursive')),
      ).thenAnswer((_) async => failingFile);
      when(() => failingFile.openWrite()).thenThrow(
        FileSystemException('No space left on device'),
      );
      when(() => failingFile.delete()).thenAnswer((_) async => failingFile);
      final failingFolder = _FullDirectory();
      when(() => failingFolder.childFile(any())).thenReturn(failingFile);
      final failingDao = _FolderFileDao(db, failingFolder);
      final failingManager = ImagesCacheManager(
        fileService: service,
        fileDao: failingDao,
        logBox: _MockLogBox(),
        fileSystem: _MemoryFileSystem(),
        repo: storageRepo,
      );
      addTearDown(() => failingManager.dispose());

      await expectLater(
        failingManager.save(url),
        throwsA(isA<FileSystemException>()),
      );

      expect(await failingDao.search(webUrls: [url]), isEmpty);
      verify(() => failingFile.delete()).called(1);
      expect(await failingManager.getFileFromCache(url), isNotNull);
    });

    test('emptyCache keeps a saved page', () async {
      await storageManager.save(url);

      await storageManager.emptyCache();

      final stored = await rows();
      expect(stored, hasLength(1));
      expect(await (await fileDao.file(stored.single)).exists(), isTrue);
    });

    test('refresh replaces a damaged stored page', () async {
      await storageManager.save(url);
      final damaged = await fileDao.file((await rows()).single);
      await damaged.writeAsBytes([0]);

      await storageManager.refresh(url);

      final stored = await rows();
      expect(stored, hasLength(1));
      expect(
        await (await fileDao.file(stored.single)).readAsBytes(),
        base64.decode(_pngBase64),
      );
      expect(await root.childDirectory('file').list().length, 1);
      expect(await storageManager.getFileFromCache(url), isNull);
    });

    test('refresh keeps the stored page without a connection', () async {
      await storageManager.save(url);
      when(
        () => service.get(any(), headers: any(named: 'headers')),
      ).thenAnswer((_) async => throw Exception('offline'));

      await expectLater(storageManager.refresh(url), throwsException);

      expect(await (await fileDao.file((await rows()).single)).exists(), isTrue);
    });

    test('refresh drops a stored page that the server refuses', () async {
      await storageManager.save(url);
      when(
        () => service.get(any(), headers: any(named: 'headers')),
      ).thenAnswer(
        (_) async =>
            throw HttpStatusException(
              statusCode: 404,
              cause: DioException(requestOptions: RequestOptions()),
            ),
      );

      await expectLater(
        storageManager.refresh(url),
        throwsA(isA<HttpStatusException>()),
      );

      expect(await rows(), isEmpty);
      expect(await root.childDirectory('file').list().length, 0);
    });

    test('refresh keeps the stored page when the server is busy', () async {
      await storageManager.save(url);
      when(
        () => service.get(any(), headers: any(named: 'headers')),
      ).thenAnswer(
        (_) async =>
            throw HttpStatusException(
              statusCode: 503,
              cause: DioException(requestOptions: RequestOptions()),
            ),
      );

      await expectLater(storageManager.refresh(url), throwsException);

      expect(await rows(), hasLength(1));
    });

    // A timeout or too many requests: a later try can work (#353).
    for (final error in [
      HttpStatusException(
        statusCode: 408,
        cause: DioException(requestOptions: RequestOptions()),
      ),
      RateLimitException(cause: DioException(requestOptions: RequestOptions())),
    ]) {
      test('refresh keeps the stored page after ${error.statusCode}', () async {
        await storageManager.save(url);
        when(
          () => service.get(any(), headers: any(named: 'headers')),
        ).thenAnswer((_) async => throw error);

        await expectLater(storageManager.refresh(url), throwsA(same(error)));

        final stored = await rows();
        expect(stored, hasLength(1));
        expect(await (await fileDao.file(stored.single)).exists(), isTrue);
      });
    }

    test('refresh does not store a page that was only cached', () async {
      await storageManager.getSingleFile(url);

      await storageManager.refresh(url);

      expect(await rows(), isEmpty);
      expect(await storageManager.getFileFromCache(url), isNull);
      expect(service.calls, 1);
    });
  });
}
