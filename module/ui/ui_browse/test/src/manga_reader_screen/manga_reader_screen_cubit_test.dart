// Tests for MangaReaderScreenCubit.recrawl: the built-in MangaDex source has
// no scraping hooks (they throw UnimplementedError by design), so recrawl
// must open the url without touching the source; scraped sources likewise
// just open the url (cached script results are evicted by RecrawlUseCase,
// issue #115).
//
// Run with: fvm flutter test test/src/manga_reader_screen/manga_reader_screen_cubit_test.dart
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/sources/manga_dex_source_external.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_cubit.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_state.dart';

import '../../mock/mock.dart';

class _FakeBuildContext extends Fake implements BuildContext {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeBuildContext());
    registerFallbackValue(MangaDexSourceExternal());
    registerFallbackValue(NextChapterDirection.next);
  });

  test('recrawl opens the url for the built-in MangaDex source', () async {
    final recrawlUseCase = MockRecrawlUseCase();
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaReaderScreenCubit(
      initialState: MangaReaderScreenState(source: MangaDexSourceExternal()),
      getChapterUseCase: MockGetChapterUseCase(),
      updateChapterUseCase: MockUpdateChapterUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      recrawlUseCase: recrawlUseCase,
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      getNeighbourChapterUseCase: MockGetNeighbourChapterUseCase(),
      listenPrefetchChapterConfig: mockListenPrefetchChapterConfig(),
    );
    addTearDown(cubit.close);

    cubit.recrawl(context: _FakeBuildContext(), url: 'https://www.mangadex.org/');
    await pumpEventQueue();

    final verification = verify(
      () => recrawlUseCase.execute(
        context: captureAny(named: 'context'),
        url: captureAny(named: 'url'),
      ),
    );
    verification.called(1);
    expect(verification.captured[1], 'https://www.mangadex.org/');
  });

  test('recrawl opens the url for a scraped source', () async {
    final source = FakeScrapedSourceExternal();
    final recrawlUseCase = MockRecrawlUseCase();
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaReaderScreenCubit(
      initialState: MangaReaderScreenState(source: source),
      getChapterUseCase: MockGetChapterUseCase(),
      updateChapterUseCase: MockUpdateChapterUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      recrawlUseCase: recrawlUseCase,
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      getNeighbourChapterUseCase: MockGetNeighbourChapterUseCase(),
      listenPrefetchChapterConfig: mockListenPrefetchChapterConfig(),
    );
    addTearDown(cubit.close);

    cubit.recrawl(context: _FakeBuildContext(), url: 'https://asurascans.com/comics/solo-swordmaster-3ec3b16f');
    await pumpEventQueue();

    final verification = verify(
      () => recrawlUseCase.execute(
        context: captureAny(named: 'context'),
        url: captureAny(named: 'url'),
      ),
    );
    verification.called(1);
    expect(verification.captured[1], 'https://asurascans.com/comics/solo-swordmaster-3ec3b16f');
  });

  group('loading flags always reset (#215)', () {
    late MockGetChapterUseCase getChapterUseCase;
    late MockUpdateChapterUseCase updateChapterUseCase;
    late MockGetNeighbourChapterUseCase getNeighbourChapterUseCase;
    late MangaReaderScreenCubit cubit;

    setUp(() {
      getChapterUseCase = MockGetChapterUseCase();
      updateChapterUseCase = MockUpdateChapterUseCase();
      getNeighbourChapterUseCase = MockGetNeighbourChapterUseCase();
      cubit = MangaReaderScreenCubit(
        initialState: MangaReaderScreenState(
          source: MangaDexSourceExternal(),
          chapterId: 'c-1',
          mangaId: 'm-1',
        ),
        getChapterUseCase: getChapterUseCase,
        updateChapterUseCase: updateChapterUseCase,
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        getNeighbourChapterUseCase: getNeighbourChapterUseCase,
        listenPrefetchChapterConfig: mockListenPrefetchChapterConfig(),
      );
    });

    test('getChapter throwing resets isLoading and reports the error (#215)', () async {
      when(
        () => getChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async => throw Exception('get failed'));
      when(
        () => getNeighbourChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          count: any(named: 'count'),
          direction: any(named: 'direction'),
        ),
      ).thenAnswer((_) async => const <Chapter>[]);

      await cubit.init(useCache: true);

      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.isLoadingNeighbourChapters, isFalse);
      expect(cubit.state.error?.toString(), contains('get failed'));
    });

    test('neighbour lookup throwing resets isLoadingNeighbourChapters (#215)', () async {
      when(
        () => getChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async => Success(const Chapter(id: 'c-1')));
      when(
        () => getNeighbourChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          count: any(named: 'count'),
          direction: any(named: 'direction'),
        ),
      ).thenAnswer((_) async => throw Exception('neighbour failed'));

      // _prefetchNeighbourChapter shares the throwing lookup and (by
      // design, best-effort) does not guard itself, so init rejects.
      await expectLater(cubit.init(useCache: true), throwsA(anything));

      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.isLoadingNeighbourChapters, isFalse);
      expect(cubit.state.error?.toString(), contains('neighbour failed'));
    });

    test('close() reaches super.close() when updateLastRead throws (#215)', () async {
      when(
        () => updateChapterUseCase.updateLastRead(
          chapterId: any(named: 'chapterId'),
        ),
      ).thenAnswer((_) async => throw Exception('db failed'));

      // The fix guarantees super.close() ran — the error still propagates
      // to the caller afterwards (the signal is kept, the teardown is not
      // skipped).
      await expectLater(cubit.close(), throwsA(anything));
      expect(cubit.isClosed, isTrue);
    });
  });
}
