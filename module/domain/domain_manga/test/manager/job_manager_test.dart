// Tests for JobManager: the job row records the source NAME (issue #220),
// and the queue runs each job once, in order, safely across dispose (issue
// #265), reader jobs first and never two at a time, and a finished chapter list
// counts as a check of its library title (issue #299). A job is pinned
// mid-execution by a GetAllChapterUseCase future the test controls (once the
// job completes, the manager's finally drains the row).
//
// Run: fvm flutter test test/manager/job_manager_test.dart
import 'dart:async';
import 'dart:convert' show base64;
import 'dart:typed_data';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart'
    show
        DioException,
        NetworkException,
        PageLoadException,
        RequestOptions,
        Result,
        SourceScriptException,
        Success;
import 'package:core_storage/core_storage.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/custom_file_service.dart';
import 'package:domain_manga/src/manager/job_manager.dart';
import 'package:domain_manga/src/use_case/chapter/get_all_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/chapter/get_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/chapter/listen_downloaded_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/manga/get_manga_use_case.dart';
import 'package:domain_manga/src/use_case/parameter/listen_search_parameter_use_case.dart';
import 'package:domain_manga/src/use_case/storage/clear_image_storage_use_case.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:file/file.dart' show Directory, File;
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import '../mock/mock_sources.dart';

class MockLogBox extends Mock implements LogBox {}

class MockImagesCacheManager extends Mock implements ImagesCacheManager {}

class MockListenSearchParameterUseCase extends Mock
    implements ListenSearchParameterUseCase {}

class MockGetAllChapterUseCase extends Mock implements GetAllChapterUseCase {}

class MockGetChapterUseCase extends Mock implements GetChapterUseCase {}

class MockGetMangaUseCase extends Mock implements GetMangaUseCase {}

/// A queue whose finished rows cannot be removed.
class _StuckJobDao extends JobDao {
  _StuckJobDao(super.db);

  @override
  Future<void> remove(int id) => Future.error(StateError('cannot remove'));
}

/// A queue that cannot store a job, for example because the disk is full.
class _FullJobDao extends JobDao {
  _FullJobDao(super.db);

  @override
  Future<void> add(JobTablesCompanion value) {
    return Future.error(StateError('disk full'));
  }
}

/// A database executor whose storage directory is an in-memory folder.
class _StorageExecutor extends MemoryExecutor {
  final Directory _root;

  const _StorageExecutor(this._root);

  @override
  Future<Directory> databaseDirectory() async => _root;
}

/// Serves PNG bytes for the end-to-end download test.
class _PngResponse implements FileServiceResponse {
  static const _base64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

  static final Uint8List bytes = base64.decode(_base64);

  @override
  Stream<List<int>> get content => Stream.value(bytes);

  @override
  String get fileExtension => '.png';

  @override
  int? get contentLength => bytes.length;

  @override
  String? get eTag => null;

  @override
  int get statusCode => 200;

  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 1));
}

class _MockFileService extends Mock implements CustomFileService {}

/// Delegates flutter_cache_manager's [FileSystem] to an in-memory one.
class _CacheFileSystem implements FileSystem {
  final MemoryFileSystem fs = MemoryFileSystem();

  @override
  Future<File> createFile(String name) async => fs.file(name);
}

/// Map-backed [CacheInfoRepository] for the end-to-end download test.
class _MemoryRepo implements CacheInfoRepository {
  final Map<String, CacheObject> _objects = {};
  int _nextId = 1;

  @override
  Future<bool> exists() async => true;

  @override
  Future<bool> open() async => true;

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) async {
    final existing = _objects[cacheObject.key];
    return existing == null ? insert(cacheObject) : update(cacheObject);
  }

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) async {
    final stored = CacheObject(
      cacheObject.url,
      key: cacheObject.key,
      id: cacheObject.id ?? _nextId++,
      relativePath: cacheObject.relativePath,
      validTill: cacheObject.validTill,
      eTag: cacheObject.eTag,
      length: cacheObject.length,
      touched: setTouchedToNow ? DateTime.now() : cacheObject.touched,
    );
    _objects[stored.key] = stored;
    return stored;
  }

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
    if (!_objects.containsKey(cacheObject.key)) return 0;
    await insert(cacheObject, setTouchedToNow: setTouchedToNow);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late JobDao jobDao;
  late MangaDao mangaDao;
  late LibraryDao libraryDao;
  late MockGetAllChapterUseCase getAllChapterUseCase;
  late MockGetChapterUseCase getChapterUseCase;
  late MockImagesCacheManager imagesCacheManager;
  late MockLogBox logBox;
  late JobManager manager;
  late JobManager Function() buildManager;

  setUpAll(() {
    registerFallbackValue(MockSourceExternal());
    registerFallbackValue(const SearchChapterParameter());
  });

  setUp(() async {
    db = AppDatabase(executor: MemoryExecutor());
    jobDao = JobDao(db);
    mangaDao = MangaDao(db);
    libraryDao = LibraryDao(db);

    // _fetchAllChapter resolves the source from the JOINED manga row; seed
    // it so the job reaches the use case instead of failing early and
    // being drained.
    await mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('m-1'),
        title: Value('Manga 1'),
        source: Value('Asura Scans'),
      ): const [],
    });

    logBox = MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );

    final listenParameter = MockListenSearchParameterUseCase();
    when(() => listenParameter.searchParameterState).thenAnswer(
      (_) =>
          BehaviorSubject<SearchMangaParameter>.seeded(const SearchMangaParameter()),
    );

    final registry = MockSourceRegistry();
    final asura = mockScrapedSource(name: 'Asura Scans');
    when(() => registry.fromName('Asura Scans')).thenReturn(asura);

    getAllChapterUseCase = MockGetAllChapterUseCase();
    when(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) => Completer<List<Chapter>>().future);

    getChapterUseCase = MockGetChapterUseCase();
    imagesCacheManager = MockImagesCacheManager();
    buildManager = () => JobManager(
      log: logBox,
      jobDao: jobDao,
      libraryDao: libraryDao,
      chapterDao: ChapterDao(db),
      manager: imagesCacheManager,
      listenSearchParameterUseCase: listenParameter,
      registry: registry,
      getChapterUseCase: () => getChapterUseCase,
      getMangaUseCase: () => MockGetMangaUseCase(),
      getAllChapterUseCase: () => getAllChapterUseCase,
    );
    manager = buildManager();
  });

  tearDown(() async {
    await manager.dispose();
    await db.close();
  });

  test('prefetchChapters records the source name, not the manga id (#220)', () async {
    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );

    // Let the queue stream emit and the manager pin the job mid-execution.
    await pumpEventQueue();

    final rows = await db.select(db.jobTables).get();
    expect(rows, hasLength(1));
    expect(rows.single.type, JobTypeEnum.prefetchChapters);
    expect(rows.single.mangaId, 'm-1');
    // The fix: source.name. The old code wrote Value(mangaId) here.
    expect(rows.single.source, 'Asura Scans');
    verify(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).called(1);
  });

  /// Holds each job inside the use case; returns one completer per call, and
  /// records the manga id of each call in [ids].
  List<Completer<List<Chapter>>> holdJobs([List<String>? ids]) {
    final completers = <Completer<List<Chapter>>>[];
    when(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((invocation) {
      ids?.add(invocation.namedArguments[#mangaId] as String);
      completers.add(Completer<List<Chapter>>());
      return completers.last.future;
    });
    return completers;
  }

  List<String> logMessages() {
    return [
      ...logBox.storage.liveStorage.data
          .whereType<analytics.LogEntryModel>()
          .map((e) => e.message),
    ];
  }

  /// Adds manga m-2 and chapter c-1 of m-1, and records each chapter and image
  /// job in [calls]. A chapter job waits for the returned completer.
  Future<Completer<Result<Chapter>>> holdReaderJobs(List<String> calls) async {
    await mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('m-2'),
        title: Value('Manga 2'),
        source: Value('Asura Scans'),
      ): const [],
    });
    await ChapterDao(db).adds(values: {
      const ChapterTablesCompanion(
        id: Value('c-1'),
        mangaId: Value('m-1'),
        chapter: Value('1'),
      ): const [],
    });

    final completer = Completer<Result<Chapter>>();
    when(
      () => getChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        chapterId: any(named: 'chapterId'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((invocation) {
      calls.add(invocation.namedArguments[#chapterId] as String);
      return completer.future;
    });
    when(() => imagesCacheManager.getSingleFile(any())).thenAnswer((
      invocation,
    ) async {
      final url = invocation.positionalArguments.single as String;
      calls.add(url);
      return MemoryFileSystem().file(url);
    });
    return completer;
  }

  test('a reader job waits for the running job, then goes first (#299)', () async {
    final calls = <String>[];
    final completers = holdJobs(calls);
    final chapter = await holdReaderJobs(calls);

    final source = mockScrapedSource(name: 'Asura Scans');
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    manager.prefetchChapters(mangaId: 'm-2', source: source);
    await pumpEventQueue();
    manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
    await pumpEventQueue();
    expect(calls, ['m-1']);

    completers.first.complete(const []);
    await pumpEventQueue();
    expect(calls, ['m-1', 'c-1']);

    chapter.complete(Success(const Chapter(id: 'c-1', images: ['i-1'])));
    await pumpEventQueue();
    expect(calls, ['m-1', 'c-1', 'i-1', 'm-2']);

    completers.last.complete(const []);
    await pumpEventQueue();
    expect(await db.select(db.jobTables).get(), isEmpty);
    expect(await manager.ongoingJobId.first, isNull);
  });

  test('a job whose row stays does not run again (#299)', () async {
    final calls = <String>[];
    await manager.dispose();
    jobDao = _StuckJobDao(db);
    manager = buildManager();
    final completers = holdJobs(calls);
    final chapter = await holdReaderJobs(calls);

    final source = mockScrapedSource(name: 'Asura Scans');
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    await pumpEventQueue();
    completers.first.complete(const []);
    await pumpEventQueue();
    manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
    await pumpEventQueue();
    chapter.complete(Success(const Chapter(id: 'c-1')));
    await pumpEventQueue();

    expect(calls, ['m-1', 'c-1']);
  });

  // An unhandled error is a fatal crash report, one for each title of an
  // update that nobody started by hand.
  test('a job that cannot be stored is logged (#299)', () async {
    await manager.dispose();
    jobDao = _FullJobDao(db);
    manager = buildManager();

    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );
    await pumpEventQueue();

    expect(logMessages(), ['Failed to add a job to the queue']);
    expect(await manager.upcomingJobLength.first, 0);
  });

  test('a job added while the last one ends runs (#299)', () async {
    final calls = <String>[];
    final completers = holdJobs(calls);
    await holdReaderJobs(calls);

    final source = mockScrapedSource(name: 'Asura Scans');
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    await pumpEventQueue();
    completers.first.complete(const []);
    manager.prefetchChapters(mangaId: 'm-2', source: source);
    await pumpEventQueue();

    expect(calls, ['m-1', 'm-2']);
  });

  test('the next job does not start during dispose (#299)', () async {
    final calls = <String>[];
    final completers = holdJobs(calls);
    await holdReaderJobs(calls);

    final source = mockScrapedSource(name: 'Asura Scans');
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    await pumpEventQueue();
    manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
    await pumpEventQueue();
    completers.first.complete(const []);
    await manager.dispose();
    await pumpEventQueue();

    expect(calls, ['m-1']);
  });

  group('check time of a library title (#299)', () {
    final source = mockScrapedSource(name: 'Asura Scans');
    final lastCheck = DateTime.utc(2026);

    setUp(() async {
      await libraryDao.add('m-1');
      await libraryDao.markChecked(mangaId: 'm-1', at: lastCheck);
    });

    Future<DateTime> checkedAt() async {
      return (await db.select(db.libraryTables).getSingle()).updatedAt;
    }

    test('a finished chapter list counts as a check', () async {
      final completers = holdJobs();
      manager.prefetchChapters(mangaId: 'm-1', source: source);
      await pumpEventQueue();
      expect((await checkedAt()).isAtSameMomentAs(lastCheck), isTrue);

      completers.first.complete(const []);
      await pumpEventQueue();

      expect((await checkedAt()).isAfter(lastCheck), isTrue);
    });

    test('a failed chapter list does not', () async {
      final completers = holdJobs();
      manager.prefetchChapters(mangaId: 'm-1', source: source);
      await pumpEventQueue();

      completers.first.completeError(Exception('page 1 failed'));
      await pumpEventQueue();

      expect(logMessages(), contains(startsWith('Failed execute job')));
      expect((await checkedAt()).isAtSameMomentAs(lastCheck), isTrue);
    });

    test('a title removed during its job is not added again', () async {
      final completers = holdJobs();
      manager.prefetchChapters(mangaId: 'm-1', source: source);
      await pumpEventQueue();

      await libraryDao.remove('m-1');
      completers.first.complete(const []);
      await pumpEventQueue();

      expect(await db.select(db.libraryTables).get(), isEmpty);
      expect(logMessages(), contains(startsWith('Success execute job')));
    });
  });

  // LogBoxBridge sends each log entry with an `error` as a crash report.
  for (final (name, error, isReported) in [
    (
      'no connection',
      NetworkException(cause: DioException(requestOptions: RequestOptions())),
      false,
    ),
    (
      'a page that did not load',
      PageLoadException('https://a.b', 'offline'),
      false,
    ),
    (
      'a script page that did not load',
      const SourceScriptException(
        function: 'chapters',
        message: 'offline',
        loadFailed: true,
      ),
      false,
    ),
    ('another failure', Exception('page 1 failed'), true),
  ]) {
    test('$name: crash report $isReported (#299)', () async {
      final completers = holdJobs();
      manager.prefetchChapters(
        mangaId: 'm-1',
        source: mockScrapedSource(name: 'Asura Scans'),
      );
      await pumpEventQueue();
      completers.first.completeError(error);
      await pumpEventQueue();

      final entry = logBox.storage.liveStorage.data
          .whereType<analytics.LogEntryModel>()
          .singleWhere((e) => e.message.startsWith('Failed execute job'));
      expect(entry.error, isReported ? '$error' : isNull);
      expect(entry.extra?['error'], isReported ? isNull : '$error');
    });
  }

  test('a manga update during a job runs it once (#265)', () async {
    final ids = <String>[];
    holdJobs(ids);

    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );
    await pumpEventQueue();

    await mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('m-1'),
        title: Value('Manga 1 renamed'),
        source: Value('Asura Scans'),
      ): const [],
    });
    await pumpEventQueue();

    expect(ids, ['m-1']);
  });

  test('the next job runs after the first (#265)', () async {
    final ids = <String>[];
    final completers = holdJobs(ids);
    await mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('m-2'),
        title: Value('Manga 2'),
        source: Value('Asura Scans'),
      ): const [],
    });

    final source = mockScrapedSource(name: 'Asura Scans');
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    manager.prefetchChapters(mangaId: 'm-2', source: source);
    await pumpEventQueue();
    expect(ids, ['m-1']);

    completers.first.complete(const []);
    await pumpEventQueue();
    expect(ids, ['m-1', 'm-2']);

    // Drain the queue, then queue again: the empty queue in between must not
    // stop the next job.
    completers.last.complete(const []);
    await pumpEventQueue();
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    await pumpEventQueue();
    expect(ids, ['m-1', 'm-2', 'm-1']);
  });

  test('no job runs after dispose (#265)', () async {
    final ids = <String>[];
    holdJobs(ids);

    await manager.dispose();
    await jobDao.add(
      JobTablesCompanion.insert(
        type: JobTypeEnum.prefetchChapters,
        source: const Value('Asura Scans'),
        mangaId: const Value('m-1'),
      ),
    );
    await pumpEventQueue();

    expect(ids, isEmpty);
  });

  test('work that ends after dispose is safe (#265)', () async {
    final errors = <Object>[];
    final completers = holdJobs();

    // Errors from the job run surface in the zone the manager was built in.
    await runZonedGuarded(() async {
      await manager.dispose();
      manager = buildManager();
      final source = mockScrapedSource(name: 'Asura Scans');
      manager.prefetchChapters(mangaId: 'm-1', source: source);
      await pumpEventQueue();

      // Still being written when the manager is disposed.
      manager.prefetchChapters(mangaId: 'm-2', source: source);
      await manager.dispose();
      await pumpEventQueue();
      await db.close();
      completers.first.complete(const []);
      await pumpEventQueue();
    }, (error, _) => errors.add(error));

    expect(completers, hasLength(1));
    expect(errors, isEmpty);
    expect(logMessages(), contains(startsWith('Failed remove job')));
  });

  test('prefetchChapters asks for 500 chapters (#265)', () async {
    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );
    await pumpEventQueue();

    final parameter =
        verify(
              () => getAllChapterUseCase.execute(
                source: any(named: 'source'),
                mangaId: any(named: 'mangaId'),
                parameter: captureAny(named: 'parameter'),
                useCache: any(named: 'useCache'),
              ),
            ).captured.single
            as SearchChapterParameter;
    expect(parameter.limit, 500);
    expect(parameter.offset, 0);
    expect(parameter.page, 1);
  });

  test('a failed chapter list is logged as failed (#265)', () async {
    when(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => throw Exception('page 1 failed'));

    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );
    await pumpEventQueue();

    expect(logMessages(), contains(startsWith('Failed execute job')));
    expect(logMessages(), isNot(contains(startsWith('Success execute job'))));
    expect(await db.select(db.jobTables).get(), isEmpty);
  });

  test('an unreadable job row is logged, not thrown (#265)', () async {
    final errors = <Object>[];
    await manager.dispose();
    await db.customStatement(
      'INSERT INTO job_tables (type, created_at, updated_at) '
      "VALUES ('unknownType', 0, 0)",
    );

    await runZonedGuarded(() async {
      manager = buildManager();
      await pumpEventQueue();
    }, (error, _) => errors.add(error));

    expect(errors, isEmpty);
    expect(logMessages(), contains('Failed to read the job queue'));
  });

  group('download (#321)', () {
    final source = mockScrapedSource(name: 'Asura Scans');
    late ChapterDao chapterDao;

    Future<void> drain() async {
      for (var i = 0; i < 20; i++) {
        await pumpEventQueue();
      }
    }

    Future<void> store(String webUrl) => db
        .into(db.fileTables)
        .insert(FileTablesCompanion.insert(webUrl: webUrl, relativePath: '$webUrl.png'));

    setUp(() async {
      chapterDao = ChapterDao(db);
      await chapterDao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-1'),
          mangaId: Value('m-1'),
          chapter: Value('1'),
        ): ['u1', 'u2'],
      });
      when(
        () => getChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          chapterId: any(named: 'chapterId'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (invocation) async => Success(
          Chapter(
            id: invocation.namedArguments[#chapterId] as String,
            images: ['u1', 'u2'],
          ),
        ),
      );
      when(() => imagesCacheManager.getSingleFile(any())).thenAnswer(
        (_) async => MemoryFileSystem().file('cached.png'),
      );
      when(() => imagesCacheManager.save(any())).thenAnswer((_) async {});
    });

    test('a download saves each page and leaves the cache-only call to prefetch', () async {
      manager.downloadChapter(
        mangaId: 'm-1',
        chapterId: 'c-1',
        source: source,
      );
      await drain();

      verify(() => imagesCacheManager.save('u1')).called(1);
      verify(() => imagesCacheManager.save('u2')).called(1);
      verifyNever(() => imagesCacheManager.getSingleFile(any()));
      clearInteractions(imagesCacheManager);

      manager.prefetchChapter(
        mangaId: 'm-1',
        chapterId: 'c-1',
        source: source,
      );
      await drain();

      verify(() => imagesCacheManager.getSingleFile('u1')).called(1);
      verify(() => imagesCacheManager.getSingleFile('u2')).called(1);
      verifyNever(() => imagesCacheManager.save(any()));
    });

    test('a downloaded chapter is not loaded again', () async {
      await store('u1');
      await store('u2');

      manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();

      verifyNever(
        () => getChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          chapterId: any(named: 'chapterId'),
          useCache: any(named: 'useCache'),
        ),
      );
      expect(await db.select(db.jobTables).get(), isEmpty);
    });

    /// How the last job asked for the chapter: true keeps the page addresses.
    bool usedCache() {
      return verify(
            () => getChapterUseCase.execute(
              source: any(named: 'source'),
              mangaId: any(named: 'mangaId'),
              chapterId: any(named: 'chapterId'),
              useCache: captureAny(named: 'useCache'),
            ),
          ).captured.single
          as bool;
    }

    test('a prefetch keeps the addresses of a stored page', () async {
      await store('u1');

      manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(usedCache(), isTrue);

      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(usedCache(), isFalse);
    });

    test('a prefetch keeps the addresses of waiting downloads', () async {
      final saving = Completer<void>();
      when(() => imagesCacheManager.save('u1')).thenAnswer((_) => saving.future);

      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(usedCache(), isFalse);

      manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      saving.complete();
      await drain();
      expect(usedCache(), isTrue);
    });

    test('a prefetch of another chapter loads new addresses', () async {
      manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(usedCache(), isFalse);
    });

    test('one chapter is complete before the next starts', () async {
      final calls = <String>[];
      await chapterDao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-2'),
          mangaId: Value('m-1'),
          chapter: Value('2'),
        ): ['v1', 'v2'],
      });
      when(
        () => getChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          chapterId: any(named: 'chapterId'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((invocation) async {
        final id = invocation.namedArguments[#chapterId] as String;
        calls.add('chapter $id');
        return Success(
          Chapter(id: id, images: id == 'c-1' ? ['u1', 'u2'] : ['v1', 'v2']),
        );
      });
      when(() => imagesCacheManager.save(any())).thenAnswer((invocation) async {
        calls.add(invocation.positionalArguments.single as String);
      });

      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-2', source: source);
      await drain();

      expect(calls, [
        'chapter c-1',
        'u1',
        'u2',
        'chapter c-2',
        'v1',
        'v2',
      ]);
    });

    test('downloadManga queues each chapter of the list', () async {
      await chapterDao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-2'),
          mangaId: Value('m-1'),
          chapter: Value('2'),
        ): ['v1'],
      });
      when(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => [
          const Chapter(id: 'c-1'),
          const Chapter(id: 'c-2'),
        ],
      );

      manager.downloadManga(mangaId: 'm-1', source: source);
      await drain();

      final parameter =
          verify(
                () => getAllChapterUseCase.execute(
                  source: any(named: 'source'),
                  mangaId: 'm-1',
                  parameter: captureAny(named: 'parameter'),
                  useCache: false,
                ),
              ).captured.single
              as SearchChapterParameter;
      expect(parameter.limit, 20);
      expect(parameter.offset, 0);
      expect(parameter.page, 1);
      expect(
        parameter.orders,
        {ChapterOrders.chapter: OrderDirections.ascending},
      );
      verify(
        () => getChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          chapterId: 'c-1',
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
      verify(
        () => getChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          chapterId: 'c-2',
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });

    test('downloadingChapterIdsStream holds only downloads', () async {
      final emitted = <Set<String>>[];
      final subscription = manager.downloadingChapterIdsStream.listen(emitted.add);
      addTearDown(() => subscription.cancel());

      manager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-2', source: source);
      await pumpEventQueue();
      manager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();

      expect(emitted.any((e) => e.contains('c-1')), isTrue);
      expect(emitted.every((e) => !e.contains('c-2')), isTrue);
    });

    test('a downloaded chapter is marked without a cache cleanup (#321)', () async {
      final root = await MemoryFileSystem().directory('/data').create(recursive: true);
      final storageDb = AppDatabase(executor: _StorageExecutor(root));
      final fileDao = FileDao(storageDb);
      final fileService = _MockFileService();
      when(() => fileService.withRejectHtml()).thenReturn(fileService);
      when(() => fileService.concurrentFetches).thenReturn(50);
      when(
        () => fileService.get(any(), headers: any(named: 'headers')),
      ).thenAnswer((_) async => _PngResponse());
      final realManager = ImagesCacheManager(
        fileService: fileService,
        fileDao: fileDao,
        logBox: logBox,
        fileSystem: _CacheFileSystem(),
        repo: _MemoryRepo(),
      );
      final realJobDao = JobDao(storageDb);
      final realChapterDao = ChapterDao(storageDb);
      await MangaDao(storageDb).adds(values: {
        const MangaTablesCompanion(
          id: Value('m-1'),
          title: Value('Manga 1'),
          source: Value('Asura Scans'),
        ): const [],
      });
      await realChapterDao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-1'),
          mangaId: Value('m-1'),
          chapter: Value('1'),
        ): ['u1', 'u2'],
      });
      final registry = MockSourceRegistry();
      when(() => registry.fromName('Asura Scans')).thenReturn(source);
      final e2eManager = JobManager(
        log: logBox,
        jobDao: realJobDao,
        libraryDao: LibraryDao(storageDb),
        chapterDao: realChapterDao,
        manager: realManager,
        listenSearchParameterUseCase: MockListenSearchParameterUseCase(),
        registry: registry,
        getChapterUseCase: () => getChapterUseCase,
        getMangaUseCase: () => MockGetMangaUseCase(),
        getAllChapterUseCase: () => getAllChapterUseCase,
      );
      final downloaded = <List<Chapter>>[];
      final subscription = ListenDownloadedChapterUseCase(
        chapterDao: realChapterDao,
      ).execute(mangaId: 'm-1').listen(downloaded.add);
      await drain();

      e2eManager.prefetchChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(await realManager.getFileFromCache('u1'), isNotNull);
      expect(downloaded.last, isEmpty);

      e2eManager.downloadChapter(mangaId: 'm-1', chapterId: 'c-1', source: source);
      await drain();
      expect(downloaded.last.map((e) => e.id), ['c-1']);

      await realManager.emptyCache();
      await drain();
      expect(downloaded.last.map((e) => e.id), ['c-1']);

      await ClearImageStorageUseCase(fileDao: fileDao).execute();
      await drain();
      expect(downloaded.last, isEmpty);

      await subscription.cancel();
      await e2eManager.dispose();
      await realManager.dispose();
      await storageDb.close();
    });
  });
}
