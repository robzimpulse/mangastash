// Tests for JobManager.prefetchChapters (issue #220): the job row must
// record the source NAME, like prefetchChapter and prefetchManga already do
// — the old code wrote Value(mangaId) into the `source` column. The row is
// read back raw from job_tables while the job is pinned mid-execution by a
// never-completing GetAllChapterUseCase (once the job completes, the
// manager's finally drains the row).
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
import 'package:manga_service_drift/src/database/memory_executor.dart';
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
  late JobManager manager;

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

    final logBox = MockLogBox();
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

    manager = JobManager(
      log: logBox,
      jobDao: jobDao,
      manager: MockImagesCacheManager(),
      listenSearchParameterUseCase: listenParameter,
      registry: registry,
      getChapterUseCase: () => MockGetChapterUseCase(),
      getMangaUseCase: () => MockGetMangaUseCase(),
      getAllChapterUseCase: () => getAllChapterUseCase,
    );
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
}
