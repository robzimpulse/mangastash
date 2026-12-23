// Add/RemoveFromLibraryUseCase must refuse (no DB write) while the manga's
// source is disabled: the managers filter disabled-source rows out of the
// library streams, so an unconditional remove would permanently delete a row
// the user can still see once the source is re-enabled, and an unconditional
// add would create an invisible row. Guards use the enabled set streamed by
// ListenSourcesUseCase.
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import '../mock/mock_sources.dart';

void main() {
  final testSources = shippedSources();
  late AppDatabase db;
  late LibraryDao libraryDao;
  late MangaDao mangaDao;
  late BehaviorSubject<List<SourceExternal>> enabledSources;
  late _MockLogBox logBox;
  late analytics.MemoryStorage memory;

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    libraryDao = LibraryDao(db);
    mangaDao = MangaDao(db);
    enabledSources = BehaviorSubject.seeded(testSources);
    logBox = _MockLogBox();
    memory = analytics.MemoryStorage();
    when(
      () => logBox.storage,
    ).thenReturn(analytics.Storage(liveDataStorage: memory));
  });

  tearDown(() async {
    await enabledSources.close();
    await db.close();
  });

  Future<void> seedManga(Manga manga) async {
    await mangaDao.adds(values: {manga.toDrift: const <String>[]});
  }

  Manga disabledManga() => const Manga(id: 'manga_0', source: 'Asura Scans');

  test('remove is refused while source is disabled and row survives', () async {
    final manga = disabledManga();
    await seedManga(manga);
    await libraryDao.add(manga.id!);

    // Disable Asura Scans.
    enabledSources.add(
      testSources.where((e) => e.name != 'Asura Scans').toList(),
    );

    final useCase = RemoveFromLibraryUseCase(
      libraryDao: libraryDao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );

    final result = await useCase.execute(manga: manga);

    expect(result, isA<Error<bool>>());
    expect(
      (result as Error<bool>).error,
      isA<SourceDisabledException>().having(
        (e) => e.sourceName,
        'sourceName',
        'Asura Scans',
      ),
    );
    // Row survives the refused remove.
    final remaining = await libraryDao.stream.first;
    expect(remaining.map((e) => e.manga?.id), ['manga_0']);
  });

  test('add is refused while source is disabled and no row is written',
      () async {
    final manga = disabledManga();
    await seedManga(manga);

    enabledSources.add(
      testSources.where((e) => e.name != 'Asura Scans').toList(),
    );

    final useCase = AddToLibraryUseCase(
      libraryDao: libraryDao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );

    final result = await useCase.execute(manga: manga);

    expect(result, isA<Error<bool>>());
    expect(
      (result as Error<bool>).error,
      isA<SourceDisabledException>().having(
        (e) => e.sourceName,
        'sourceName',
        'Asura Scans',
      ),
    );
    final rows = await libraryDao.stream.first;
    expect(rows, isEmpty);
  });

  test('remove and add succeed while source is enabled', () async {
    final manga = disabledManga();
    await seedManga(manga);

    final remove = RemoveFromLibraryUseCase(
      libraryDao: libraryDao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );
    final add = AddToLibraryUseCase(
      libraryDao: libraryDao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );

    expect(await add.execute(manga: manga), isA<Success<bool>>());
    var rows = await libraryDao.stream.first;
    expect(rows.map((e) => e.manga?.id), ['manga_0']);

    expect(await remove.execute(manga: manga), isA<Success<bool>>());
    rows = await libraryDao.stream.first;
    expect(rows, isEmpty);
  });

  void expectLogged(String error) {
    final log = memory.data.whereType<analytics.LogEntryModel>().single;
    // LogBoxBridge reports only entries with an error to the crash reporter.
    expect(log.error, 'Exception: $error');
    expect(log.stackTrace, isNotEmpty);
    expect(log.extra, {'source': 'Asura Scans', 'mangaId': 'manga_0'});
  }

  // Issue #262: the write was not awaited, so its error escaped as an
  // unhandled async error and the use case still answered Success. The crash
  // reporter must get it too, so the use case also logs it.
  test('a failed write returns Error for add', () async {
    final dao = _MockLibraryDao();
    when(() => dao.add(any())).thenAnswer((_) async => throw Exception('add'));

    final useCase = AddToLibraryUseCase(
      libraryDao: dao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );

    expect(await useCase.execute(manga: disabledManga()), isA<Error<bool>>());
    expectLogged('add');
  });

  test('a failed write returns Error for remove', () async {
    final dao = _MockLibraryDao();
    when(
      () => dao.remove(any()),
    ).thenAnswer((_) async => throw Exception('remove'));

    final useCase = RemoveFromLibraryUseCase(
      libraryDao: dao,
      listenSourcesUseCase: _FakeListenSources(enabledSources),
      logBox: logBox,
    );

    expect(await useCase.execute(manga: disabledManga()), isA<Error<bool>>());
    expectLogged('remove');
  });
}

class _MockLibraryDao extends Mock implements LibraryDao {}

class _MockLogBox extends Mock implements analytics.LogBox {}

class _FakeListenSources implements ListenSourcesUseCase {
  _FakeListenSources(this._sources);

  final BehaviorSubject<List<SourceExternal>> _sources;

  @override
  ValueStream<List<SourceExternal>> get sourceStateStream => _sources.stream;
}
