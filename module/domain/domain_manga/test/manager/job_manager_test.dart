// Tests for JobManager: the job row records the source NAME (issue #220),
// and the queue runs each job once, in order, safely across dispose (issue
// #265). A job is pinned mid-execution by a GetAllChapterUseCase future the
// test controls (once the job completes, the manager's finally drains the row).
//
// Run: fvm flutter test test/manager/job_manager_test.dart
import 'dart:async';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/manager/job_manager.dart';
import 'package:domain_manga/src/use_case/chapter/get_all_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/chapter/get_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/manga/get_manga_use_case.dart';
import 'package:domain_manga/src/use_case/parameter/listen_search_parameter_use_case.dart';
import 'package:entity_manga/entity_manga.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late JobDao jobDao;
  late MangaDao mangaDao;
  late MockGetAllChapterUseCase getAllChapterUseCase;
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

    buildManager = () => JobManager(
      log: logBox,
      jobDao: jobDao,
      manager: MockImagesCacheManager(),
      listenSearchParameterUseCase: listenParameter,
      registry: registry,
      getChapterUseCase: () => MockGetChapterUseCase(),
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
    await Future<void>.delayed(const Duration(milliseconds: 50));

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

  Future<void> pump() {
    return Future<void>.delayed(const Duration(milliseconds: 50));
  }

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

  test('a manga update during a job runs it once (#265)', () async {
    final ids = <String>[];
    holdJobs(ids);

    manager.prefetchChapters(
      mangaId: 'm-1',
      source: mockScrapedSource(name: 'Asura Scans'),
    );
    await pump();

    await mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('m-1'),
        title: Value('Manga 1 renamed'),
        source: Value('Asura Scans'),
      ): const [],
    });
    await pump();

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
    await pump();
    expect(ids, ['m-1']);

    completers.first.complete(const []);
    await pump();
    expect(ids, ['m-1', 'm-2']);

    // Drain the queue, then queue again: the empty queue in between must not
    // stop the next job.
    completers.last.complete(const []);
    await pump();
    manager.prefetchChapters(mangaId: 'm-1', source: source);
    await pump();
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
    await pump();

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
      await pump();

      // Still being written when the manager is disposed.
      manager.prefetchChapters(mangaId: 'm-2', source: source);
      await manager.dispose();
      await pump();
      await db.close();
      completers.first.complete(const []);
      await pump();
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
    await pump();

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
    await pump();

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
      await pump();
    }, (error, _) => errors.add(error));

    expect(errors, isEmpty);
    expect(logMessages(), contains('Failed to read the job queue'));
  });
}
