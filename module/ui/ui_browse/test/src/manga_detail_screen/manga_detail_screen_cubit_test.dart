// Tests for MangaDetailScreenCubit, grouped by the fix that introduced each
// case:
//
//   - recrawl — the built-in MangaDex source has no scraping hooks (they
//     throw UnimplementedError by design), so recrawl must just open the url;
//     plus #130, recrawl must await the re-crawl (which evicts the cached
//     script results once the webview closes, issue #115) before refetching.
//   - init (#122) — loading/paging flags must never be stranded by a throw.
//   - in-flight guards (#127) — repeat taps on addToLibrary and prefetch are
//     no-ops, and chapters already in the job queue are not re-enqueued.
//   - download (#119) — All/Unread scoping, the enqueued-count contract the
//     screen's snackbars depend on, the synchronous staging of queued ids, the
//     isPrefetchingAll lane, and downloadManga / downloadChapter.
//   - prefetchManga (#328) — queues the given title, not the open one.
//   - failed chapter list (#265) — the bulk actions queue nothing; prefetch
//     completes, the downloads throw so the screen can say why.
//   - reload (#268) — a late first load changes nothing, a failed cache clear
//     ends in an error, and a refresh empties the similar list.
//   - genre ids (#325) — a scraped manga gets its genre ids from the genre
//     list of the source before Similar loads.
//
// Run with: fvm flutter test test/src/manga_detail_screen/manga_detail_screen_cubit_test.dart
import 'dart:async';

import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen_cubit.dart';
import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen_state.dart';
import 'package:ui_browse/src/util/library_failure.dart';

import '../../mock/mock.dart';

class _FakeBuildContext extends Fake implements BuildContext {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeBuildContext());
    registerFallbackValue(const Manga());
    registerFallbackValue(MangaDexSourceExternal());
    registerFallbackValue(
      const SourceSearchMangaParameter(source: '', parameter: SearchMangaParameter()),
    );
    registerFallbackValue(
      SourceSearchChapterParameter(
        source: '',
        parameter: const SearchChapterParameter(),
        mangaId: '',
      ),
    );
  });

  group('library failures (#286)', () {
    const manga = Manga(id: 'm-1', source: 'Manga Dex');
    final error = Exception('write failed');
    final failedAdd = LibraryFailure(isRemoving: false, error: error);
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late MockRemoveFromLibraryUseCase removeFromLibraryUseCase;
    late MangaDetailScreenCubit cubit;

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      removeFromLibraryUseCase = MockRemoveFromLibraryUseCase();
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      when(
        () => removeFromLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      cubit = MangaDetailScreenCubit(
        initialState: const MangaDetailScreenState(),
        getMangaUseCase: MockGetMangaUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        searchChapterUseCase: MockSearchChapterUseCase(),
        addToLibraryUseCase: addToLibraryUseCase,
        removeFromLibraryUseCase: removeFromLibraryUseCase,
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: MockGetAllChapterUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        listenDownloadedChapterUseCase: MockListenDownloadedChapterUseCase(),
      );
      addTearDown(cubit.close);
    });

    test('a failed add is in the state', () async {
      await cubit.addToLibrary(manga: manga);

      expect(cubit.state.libraryFailure, failedAdd);
      expect(cubit.state.libraryMangaIds, isEmpty);
      expect(cubit.state.pendingLibraryMangaIds, isEmpty);
    });

    test('a failed remove is in the state', () async {
      cubit.emit(cubit.state.copyWith(libraryMangaIds: {'m-1'}));

      await cubit.addToLibrary(manga: manga);

      expect(
        cubit.state.libraryFailure,
        LibraryFailure(isRemoving: true, error: error),
      );
    });

    test('the same failure twice is reported twice', () async {
      final failures = <LibraryFailure?>[];
      final subscription = cubit.stream
          .map((e) => e.libraryFailure)
          .distinct()
          .listen(failures.add);
      addTearDown(subscription.cancel);

      await cubit.addToLibrary(manga: manga);
      await cubit.addToLibrary(manga: manga);
      await pumpEventQueue();

      expect(failures, [null, failedAdd, null, failedAdd]);
    });

    test('a successful change clears the failure', () async {
      await cubit.addToLibrary(manga: manga);
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Success<bool>(true));

      await cubit.addToLibrary(manga: manga);

      expect(cubit.state.libraryFailure, isNull);
    });
  });

  test('recrawl opens the url for the built-in MangaDex source', () async {
    final recrawlUseCase = MockRecrawlUseCase();
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaDetailScreenCubit(
      initialState: MangaDetailScreenState(source: MangaDexSourceExternal()),
      getMangaUseCase: MockGetMangaUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      searchChapterUseCase: MockSearchChapterUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenPrefetchUseCase: mockListenPrefetchUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getAllChapterUseCase: MockGetAllChapterUseCase(),
      recrawlUseCase: recrawlUseCase,
      getTagsUseCase: MockGetTagsUseCase(),
      listenDownloadedChapterUseCase: MockListenDownloadedChapterUseCase(),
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

  test('recrawl loads nothing after a close (#371)', () async {
    final visit = Completer<void>();
    final recrawlUseCase = MockRecrawlUseCase();
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) => visit.future);
    final getMangaUseCase = MockGetMangaUseCase();
    when(
      () => getMangaUseCase.execute(
        mangaId: any(named: 'mangaId'),
        source: any(named: 'source'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Error<Manga>(Exception('offline')));
    final listenDownloadedChapterUseCase =
        MockListenDownloadedChapterUseCase();
    when(
      () => listenDownloadedChapterUseCase.execute(
        mangaId: any(named: 'mangaId'),
      ),
    ).thenAnswer((_) => const Stream.empty());

    final cubit = MangaDetailScreenCubit(
      initialState: MangaDetailScreenState(
        source: MangaDexSourceExternal(),
        mangaId: 'm-1',
      ),
      getMangaUseCase: getMangaUseCase,
      searchMangaUseCase: MockSearchMangaUseCase(),
      searchChapterUseCase: MockSearchChapterUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenPrefetchUseCase: mockListenPrefetchUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getAllChapterUseCase: MockGetAllChapterUseCase(),
      recrawlUseCase: recrawlUseCase,
      getTagsUseCase: MockGetTagsUseCase(),
      listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
    );
    addTearDown(cubit.close);

    final recrawl = cubit.recrawl(
      context: _FakeBuildContext(),
      url: 'https://host/page',
    );
    await cubit.close();
    visit.complete();
    await recrawl;

    verifyZeroInteractions(getMangaUseCase);
  });

  test('recrawl opens the url for a scraped source', () async {
    final source = FakeScrapedSourceExternal();
    final recrawlUseCase = MockRecrawlUseCase();
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaDetailScreenCubit(
      initialState: MangaDetailScreenState(source: source),
      getMangaUseCase: MockGetMangaUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      searchChapterUseCase: MockSearchChapterUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenPrefetchUseCase: mockListenPrefetchUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getAllChapterUseCase: MockGetAllChapterUseCase(),
      recrawlUseCase: recrawlUseCase,
      getTagsUseCase: MockGetTagsUseCase(),
      listenDownloadedChapterUseCase: MockListenDownloadedChapterUseCase(),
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

  group('MangaDetailScreenCubit.init (issue #122 hardening)', () {
    test(
      'nextChapter resets the paging flag when the fetch throws (review on #160)',
      () async {
        final searchChapterUseCase = MockSearchChapterUseCase();
        when(
          () => searchChapterUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenThrow(Exception('fetch failed'));
        // The constructor subscribes to the downloaded-chapter stream as
        // soon as the state carries a mangaId.
        final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
        when(
          () => listenDownloadedChapterUseCase.execute(
            mangaId: any(named: 'mangaId'),
          ),
        ).thenAnswer((_) => const Stream.empty());

        final cubit = MangaDetailScreenCubit(
          initialState: MangaDetailScreenState(
            source: MangaDexSourceExternal(),
            mangaId: 'm-1',
          ),
          getMangaUseCase: MockGetMangaUseCase(),
          searchMangaUseCase: MockSearchMangaUseCase(),
          searchChapterUseCase: searchChapterUseCase,
          addToLibraryUseCase: MockAddToLibraryUseCase(),
          removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
          listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
          listenPrefetchUseCase: mockListenPrefetchUseCase(),
          prefetchMangaUseCase: MockPrefetchMangaUseCase(),
          prefetchChapterUseCase: MockPrefetchChapterUseCase(),
          downloadUseCase: mockDownloadUseCase(),
          listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
          listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
          getAllChapterUseCase: MockGetAllChapterUseCase(),
          recrawlUseCase: MockRecrawlUseCase(),
          getTagsUseCase: MockGetTagsUseCase(),
          listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
        );
        addTearDown(cubit.close);

        cubit.emit(cubit.state.copyWith(hasNextPageChapter: true));

        await cubit.nextChapter();

        expect(cubit.state.isPagingNextPageChapter, isFalse);
        expect(cubit.state.errorChapters, isA<Exception>());
      },
    );

    test(
      'nextSimilarManga resets the paging flag when the fetch throws (review on #160)',
      () async {
        final searchMangaUseCase = MockSearchMangaUseCase();
        when(
          () => searchMangaUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenThrow(Exception('fetch failed'));
        // The constructor subscribes to the downloaded-chapter stream as
        // soon as the state carries a mangaId.
        final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
        when(
          () => listenDownloadedChapterUseCase.execute(
            mangaId: any(named: 'mangaId'),
          ),
        ).thenAnswer((_) => const Stream.empty());

        final cubit = MangaDetailScreenCubit(
          initialState: MangaDetailScreenState(
            source: MangaDexSourceExternal(),
            mangaId: 'm-1',
          ),
          getMangaUseCase: MockGetMangaUseCase(),
          searchMangaUseCase: searchMangaUseCase,
          searchChapterUseCase: MockSearchChapterUseCase(),
          addToLibraryUseCase: MockAddToLibraryUseCase(),
          removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
          listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
          listenPrefetchUseCase: mockListenPrefetchUseCase(),
          prefetchMangaUseCase: MockPrefetchMangaUseCase(),
          prefetchChapterUseCase: MockPrefetchChapterUseCase(),
          downloadUseCase: mockDownloadUseCase(),
          listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
          listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
          getAllChapterUseCase: MockGetAllChapterUseCase(),
          recrawlUseCase: MockRecrawlUseCase(),
          getTagsUseCase: MockGetTagsUseCase(),
          listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
        );
        addTearDown(cubit.close);

        cubit.emit(
          cubit.state.copyWith(
            hasNextPageSimilarManga: true,
            // _fetchSimilarManga early-returns without a parameter.
            similarMangaParameter: const SearchMangaParameter(page: 1),
          ),
        );

        await cubit.nextSimilarManga();

        expect(cubit.state.isPagingNextPageSimilarManga, isFalse);
        expect(cubit.state.errorSimilarManga, isA<Exception>());
      },
    );

    test(
      'init resets every loading flag and emits errorManga when the manga fetch throws',
      () async {
        final getMangaUseCase = MockGetMangaUseCase();
        final searchMangaUseCase = MockSearchMangaUseCase();
        final searchChapterUseCase = MockSearchChapterUseCase();
        // The constructor subscribes to the downloaded-chapter stream as
        // soon as the state carries a mangaId.
        final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
        when(
          () => listenDownloadedChapterUseCase.execute(
            mangaId: any(named: 'mangaId'),
          ),
        ).thenAnswer((_) => const Stream.empty());
        // Chapters and similar manga fail softly (Error results) so only the
        // manga fetch throws.
        when(
          () => searchChapterUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenAnswer(
          (_) async => Error<Pagination<Chapter>>(
            Exception('stubbed off in test'),
          ),
        );
        when(
          () => searchMangaUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenAnswer(
          (_) async => Error<Pagination<Manga>>(
            Exception('stubbed off in test'),
          ),
        );
        when(
          () => getMangaUseCase.execute(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            useCache: any(named: 'useCache'),
          ),
        ).thenThrow(Exception('fetch failed'));

        final cubit = MangaDetailScreenCubit(
          initialState: MangaDetailScreenState(
            source: MangaDexSourceExternal(),
            mangaId: 'm-1',
          ),
          getMangaUseCase: getMangaUseCase,
          searchMangaUseCase: searchMangaUseCase,
          searchChapterUseCase: searchChapterUseCase,
          addToLibraryUseCase: MockAddToLibraryUseCase(),
          removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
          listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
          listenPrefetchUseCase: mockListenPrefetchUseCase(),
          prefetchMangaUseCase: MockPrefetchMangaUseCase(),
          prefetchChapterUseCase: MockPrefetchChapterUseCase(),
          downloadUseCase: mockDownloadUseCase(),
          listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
          listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
          getAllChapterUseCase: MockGetAllChapterUseCase(),
          recrawlUseCase: MockRecrawlUseCase(),
          getTagsUseCase: MockGetTagsUseCase(),
          listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
        );
        addTearDown(cubit.close);

        await cubit.init();

        expect(cubit.state.isLoadingManga, isFalse);
        expect(cubit.state.errorManga, isA<Exception>());
        // The chapter and similar-manga phases still ran and finished.
        expect(cubit.state.isLoadingChapters, isFalse);
        expect(cubit.state.isLoadingSimilarManga, isFalse);
      },
    );
  });

  // Issue #127: mutating actions on the detail screen need in-flight
  // guards — the favorite toggle must no-op while the same manga's toggle
  // is pending, and prefetch-all must not re-enter across its internal
  // await nor re-enqueue chapters already sitting in the job queue.
  group('in-flight guards (#127)', () {
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late MockGetAllChapterUseCase getAllChapterUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late MangaDetailScreenCubit cubit;

    MangaDetailScreenCubit buildCubit({MangaDetailScreenState? initialState}) {
      return MangaDetailScreenCubit(
        initialState:
            initialState ??
            MangaDetailScreenState(
              manga: const Manga(id: 'm-1', source: 'Manga Dex'),
            ),
        getMangaUseCase: MockGetMangaUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        searchChapterUseCase: MockSearchChapterUseCase(),
        addToLibraryUseCase: addToLibraryUseCase,
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: mockDownloadUseCase(),
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: getAllChapterUseCase,
        recrawlUseCase: MockRecrawlUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        listenDownloadedChapterUseCase: MockListenDownloadedChapterUseCase(),
      );
    }

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      getAllChapterUseCase = MockGetAllChapterUseCase();
      prefetchChapterUseCase = MockPrefetchChapterUseCase();
    });

    test('a second favorite tap while the first is pending is ignored', () async {
      cubit = buildCubit();
      addTearDown(cubit.close);
      final gate = Completer<Result<bool>>();
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) => gate.future);

      const manga = Manga(id: 'm-1', source: 'Manga Dex');
      final first = cubit.addToLibrary(manga: manga);
      await pumpEventQueue();
      final second = cubit.addToLibrary(manga: manga);
      await pumpEventQueue();

      verify(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).called(1);

      gate.complete(Success<bool>(true));
      await Future.wait([first, second]);
    });

    test('prefetch is ignored while a prefetch-all is already running', () async {
      cubit = buildCubit();
      addTearDown(cubit.close);
      final gate = Completer<List<Chapter>>();
      when(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).thenAnswer((_) => gate.future);

      final first = cubit.prefetch();
      await pumpEventQueue();
      expect(cubit.state.isPrefetchingAll, isTrue);
      final second = cubit.prefetch();
      await pumpEventQueue();

      verify(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).called(1);

      gate.complete([const Chapter(id: 'c-1')]);
      await Future.wait([first, second]);
      expect(cubit.state.isPrefetchingAll, isFalse);
    });

    test('prefetch skips chapters already queued in the job queue', () async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          prefetchedChapterIds: const {'c-1'},
        ),
      );
      addTearDown(cubit.close);
      when(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).thenAnswer(
        (_) async => const [Chapter(id: 'c-1'), Chapter(id: 'c-2')],
      );

      await cubit.prefetch();

      final verification = verify(
        () => prefetchChapterUseCase.prefetchChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: captureAny(named: 'chapterId'),
        ),
      );
      verification.called(1);
      expect(verification.captured, ['c-2']);
      expect(cubit.state.isPrefetchingAll, isFalse);
    });

    // Issue #130: recrawl fired the use case without awaiting it before
    // refreshing, so the refresh could serve the old cached page while the
    // headless browser was still re-crawling.
    test('recrawl awaits the re-crawl before refreshing (#130)', () async {
      final recrawlUseCase = MockRecrawlUseCase();
      final getMangaUseCase = MockGetMangaUseCase();
      final searchChapterUseCase = MockSearchChapterUseCase();
      final searchMangaUseCase = MockSearchMangaUseCase();
      final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
      when(
        () => listenDownloadedChapterUseCase.execute(
          mangaId: any(named: 'mangaId'),
        ),
      ).thenAnswer((_) => const Stream.empty());
      final gate = Completer<void>();
      when(
        () => recrawlUseCase.execute(
          context: any(named: 'context'),
          url: any(named: 'url'),
        ),
      ).thenAnswer((_) => gate.future);
      when(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async => Error<Manga>(Exception('stubbed off in test')));
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Error<Pagination<Chapter>>(Exception('stubbed off in test')),
      );
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Error<Pagination<Manga>>(Exception('stubbed off in test')),
      );
      when(
        () => searchChapterUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});

      cubit = MangaDetailScreenCubit(
        initialState: MangaDetailScreenState(
          source: MangaDexSourceExternal(),
          mangaId: 'm-1',
        ),
        getMangaUseCase: getMangaUseCase,
        searchMangaUseCase: searchMangaUseCase,
        searchChapterUseCase: searchChapterUseCase,
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: MockGetAllChapterUseCase(),
        recrawlUseCase: recrawlUseCase,
        getTagsUseCase: MockGetTagsUseCase(),
        listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
      );
      addTearDown(cubit.close);

      cubit.recrawl(
        context: _FakeBuildContext(),
        url: 'https://scraped.example.com/comics/solo',
      );
      await pumpEventQueue();

      // While the headless browser is still re-crawling, the refresh must
      // not have started — it would read the old cached page.
      verifyNever(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      );

      gate.complete();
      await pumpEventQueue();

      verify(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });
  });

  // Issue #119: download enqueues chapters onto the prefetch pipeline. Two
  // contracts matter to the screen that calls it — the returned count is what
  // separates "queued work" from "nothing to queue", and a second tap must not
  // re-enqueue chapters whose ids are still travelling back through the async
  // chapterIdsStream hop.
  group('download (#321)', () {
    late MockGetAllChapterUseCase getAllChapterUseCase;
    late MockPrefetchMangaUseCase prefetchMangaUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late MockDownloadUseCase downloadUseCase;
    late MangaDetailScreenCubit downloadCubit;

    /// Builds the subject, publishes it as [downloadCubit], and registers its
    /// own teardown. Tests assign `downloadCubit = buildCubit(...)` so a custom
    /// initialState is one argument away.
    ///
    /// The default state carries the identity `MangaDetailScreen.create` puts
    /// in from the route params — mangaId AND source — because download()
    /// resolves its target from those two, not from the loaded record (see the
    /// guard tests below).
    MangaDetailScreenCubit buildCubit({MangaDetailScreenState? initialState}) {
      // The constructor subscribes to the downloaded-chapter stream as soon as
      // the state carries a mangaId; unstubbed, the mock returns null.
      final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
      when(
        () => listenDownloadedChapterUseCase.execute(
          mangaId: any(named: 'mangaId'),
        ),
      ).thenAnswer((_) => const Stream.empty());
      downloadCubit = MangaDetailScreenCubit(
        initialState:
            initialState ??
            MangaDetailScreenState(
              mangaId: 'm-1',
              manga: const Manga(id: 'm-1', source: 'Manga Dex'),
              source: MangaDexSourceExternal(),
            ),
        getMangaUseCase: MockGetMangaUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        searchChapterUseCase: MockSearchChapterUseCase(),
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: prefetchMangaUseCase,
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: downloadUseCase,
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: getAllChapterUseCase,
        recrawlUseCase: MockRecrawlUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
      );
      // The constructor registers four stream subscriptions plus, when the
      // state carries a mangaId, a fifth for the downloaded-chapter listener —
      // close() is what cancels them, so an unclosed cubit leaks every one.
      addTearDown(downloadCubit.close);
      return downloadCubit;
    }

    setUp(() {
      getAllChapterUseCase = MockGetAllChapterUseCase();
      prefetchMangaUseCase = MockPrefetchMangaUseCase();
      prefetchChapterUseCase = MockPrefetchChapterUseCase();
      downloadUseCase = mockDownloadUseCase();
    });

    void stubChapters(List<Chapter> chapters) {
      when(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).thenAnswer((_) async => chapters);
    }

    // The menu of a similar title: it queues that title, not the open one.
    group('prefetchManga (#328)', () {
      void verifyQueued({required int times}) {
        verify(
          () => prefetchMangaUseCase.prefetchManga(
            mangaId: 's-1',
            source: any(named: 'source'),
          ),
        ).called(times);
        verify(
          () => prefetchChapterUseCase.prefetchChapters(
            mangaId: 's-1',
            source: any(named: 'source'),
          ),
        ).called(times);
        verifyNoMoreInteractions(prefetchMangaUseCase);
        verifyNoMoreInteractions(prefetchChapterUseCase);
      }

      test('queues the details and the chapter list of the given title', () {
        buildCubit().prefetchManga(manga: const Manga(id: 's-1'));

        expect(downloadCubit.state.prefetchedMangaIds, {'s-1'});
        expect(downloadCubit.state.isPrefetchingAll, isFalse);
        verifyQueued(times: 1);
        verifyZeroInteractions(getAllChapterUseCase);
      });

      test('a queued title is not queued again', () {
        buildCubit()
          ..prefetchManga(manga: const Manga(id: 's-1'))
          ..prefetchManga(manga: const Manga(id: 's-1'));

        verifyQueued(times: 1);
      });

      // For example a running Download of that title.
      test('a title with another job in the queue is not queued', () {
        buildCubit(
          initialState: MangaDetailScreenState(
            mangaId: 'm-1',
            source: MangaDexSourceExternal(),
            prefetchedMangaIds: const {'s-1'},
          ),
        ).prefetchManga(manga: const Manga(id: 's-1'));

        verifyZeroInteractions(prefetchMangaUseCase);
        verifyZeroInteractions(prefetchChapterUseCase);
      });

      test('does nothing without an id or a source', () {
        buildCubit()
          ..prefetchManga(manga: const Manga())
          ..prefetchManga(manga: const Manga(id: ''));
        expect(downloadCubit.state.prefetchedMangaIds, isEmpty);

        buildCubit(initialState: const MangaDetailScreenState(mangaId: 'm-1'))
            .prefetchManga(manga: const Manga(id: 's-1'));
        expect(downloadCubit.state.prefetchedMangaIds, isEmpty);

        verifyZeroInteractions(prefetchMangaUseCase);
        verifyZeroInteractions(prefetchChapterUseCase);
      });
    });

    group('a failed chapter list (#265)', () {
      final failure = Exception('page 1 failed');

      setUp(() {
        when(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        ).thenAnswer((_) async => throw failure);
        downloadCubit = buildCubit();
      });

      void expectNothingQueued() {
        expect(downloadCubit.state.isPrefetchingAll, isFalse);
        verifyNever(
          () => downloadUseCase.downloadChapter(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        );
      }

      test('prefetch completes and queues nothing', () async {
        await downloadCubit.prefetch();
        expectNothingQueued();
      });

      test('download throws and queues nothing', () async {
        await expectLater(
          downloadCubit.download(option: DownloadOption.all),
          throwsA(same(failure)),
        );
        expectNothingQueued();
      });

      test('similar manga download throws and queues nothing', () async {
        await expectLater(
          downloadCubit.downloadManga(manga: const Manga(id: 'm-2')),
          throwsA(same(failure)),
        );
        expectNothingQueued();
      });
    });

    test('download all enqueues one job per unqueued chapter', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          source: MangaDexSourceExternal(),
          downloadingChapterIds: const {'a'},
        ),
      );
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.all,
      );

      expect(enqueued, 1);
      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: 'm-1',
          source: any(named: 'source'),
          chapterId: 'b',
        ),
      ).called(1);
      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: 'a',
        ),
      );
      expect(downloadCubit.state.isPrefetchingAll, isFalse);
    });

    test('download unread with everything read enqueues nothing', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          source: MangaDexSourceExternal(),
          histories: const {'a': Chapter(id: 'a')},
        ),
      );
      stubChapters(const [Chapter(id: 'a')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.unread,
      );

      expect(enqueued, 0);
      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
      expect(downloadCubit.state.isPrefetchingAll, isFalse);
    });

    // The scope only differs for read chapters: "unread" must still queue an
    // unread one sitting next to a read sibling, otherwise the option would
    // degrade into "enqueue nothing".
    test('download unread still enqueues the chapters with no read history', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          source: MangaDexSourceExternal(),
          histories: const {'a': Chapter(id: 'a')},
        ),
      );
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.unread,
      );

      expect(enqueued, 1);
      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: 'b',
        ),
      ).called(1);
    });

    test('download returns 0 when every chapter is already queued', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          source: MangaDexSourceExternal(),
          downloadingChapterIds: const {'a', 'b'},
        ),
      );
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.all,
      );

      expect(enqueued, 0);
      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
    });

    // chapterIdsStream is stubbed to an empty stream — it never emits, so the
    // queued set can only come from download's own synchronous emit. Without
    // it the second tap reads the same state and re-enqueues every chapter.
    test('a double tap enqueues once', () async {
      downloadCubit = buildCubit();
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final first = await downloadCubit.download(option: DownloadOption.all);
      final second = await downloadCubit.download(option: DownloadOption.all);

      expect(first, 2);
      expect(second, 0);
      final verification = verify(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: captureAny(named: 'chapterId'),
        ),
      );
      verification.called(2);
      expect(verification.captured, ['a', 'b']);
      expect(downloadCubit.state.prefetchedChapterIds, {'a', 'b'});
      expect(downloadCubit.state.downloadingChapterIds, {'a', 'b'});
    });

    test('download is ignored while another run is already in flight', () async {
      downloadCubit = buildCubit();
      final gate = Completer<List<Chapter>>();
      when(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).thenAnswer((_) => gate.future);

      final first = downloadCubit.download(option: DownloadOption.all);
      await pumpEventQueue();
      expect(downloadCubit.state.isPrefetchingAll, isTrue);
      final second = await downloadCubit.download(option: DownloadOption.all);

      expect(second, 0);
      verify(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      ).called(1);

      gate.complete(const [Chapter(id: 'a')]);
      expect(await first, 1);
      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      ).called(1);
      expect(downloadCubit.state.isPrefetchingAll, isFalse);
    });

    // Identity comes from state.manga?.id ?? state.mangaId plus state.source
    // (same as _fetchManga), so a state carrying no id at all is the only
    // "no manga to download" case left. Task 5 turns the 0 into the snackbar,
    // so this guard is the whole "safe no-op" contract.
    test(
      'download returns 0 without fetching when the state carries no id',
      () async {
        downloadCubit = buildCubit(
          initialState: const MangaDetailScreenState(),
        );

        final enqueued = await downloadCubit.download(
          option: DownloadOption.all,
        );

        expect(enqueued, 0);
        verifyNever(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        );
        verifyNever(
          () => downloadUseCase.downloadChapter(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        );
        expect(downloadCubit.state.isPrefetchingAll, isFalse);
      },
    );

    // state.source is resolved once at construction from the route param, so
    // "no source" is the whole guard — the manga's own `source` string is no
    // longer consulted and an unresolvable one cannot block the download.
    test(
      'download returns 0 without fetching when the state carries no source',
      () async {
        downloadCubit = buildCubit(
          initialState: const MangaDetailScreenState(
            mangaId: 'm-1',
            manga: Manga(id: 'm-1', source: 'Manga Dex'),
          ),
        );

        final enqueued = await downloadCubit.download(
          option: DownloadOption.all,
        );

        expect(enqueued, 0);
        verifyNever(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        );
        verifyNever(
          () => downloadUseCase.downloadChapter(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        );
        expect(downloadCubit.state.isPrefetchingAll, isFalse);
      },
    );

    // GetMangaUseCase returning an Error is routine on scraped sources (issue
    // #119 review), and initChapter still populates the chapter list from the
    // route identity. Downloading from that state must enqueue, not report
    // "Nothing to download" for a chapter list the user can see.
    test('download enqueues when only the manga record failed to load', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          source: MangaDexSourceExternal(),
        ),
      );
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.all,
      );

      expect(enqueued, 2);
      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: 'm-1',
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      ).called(2);
    });

    test('downloadChapter enqueues when the manga record failed to load', () {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          source: MangaDexSourceExternal(),
        ),
      );

      downloadCubit.downloadChapter(chapterId: 'a');

      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: 'm-1',
          source: any(named: 'source'),
          chapterId: 'a',
        ),
      ).called(1);
      // The row still shows its spinner — this chapter belongs to the manga on
      // screen, so staging it is meaningful here (unlike downloadManga).
      expect(downloadCubit.state.prefetchedChapterIds, {'a'});
    });

    test('downloadChapter enqueues nothing without a source', () {
      downloadCubit = buildCubit(
        initialState: const MangaDetailScreenState(
          mangaId: 'm-1',
          manga: Manga(id: 'm-1', source: 'Manga Dex'),
        ),
      );

      downloadCubit.downloadChapter(chapterId: 'a');

      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
      expect(downloadCubit.state.prefetchedChapterIds, isEmpty);
    });

    // The similar-manga long press. It used to route through download(), which
    // reads state.manga — so it downloaded whatever was on screen while the
    // snackbar named the long-pressed title.
    group('downloadManga — the similar-manga long press (#119)', () {
      const similar = Manga(id: 's-1', source: 'Manga Dex');

      test('fetches and enqueues for the manga it was given, not the screen', () async {
        downloadCubit = buildCubit();
        stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

        final enqueued = await downloadCubit.downloadManga(manga: similar);

        expect(enqueued, 2);
        final fetched = verify(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: captureAny(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        );
        fetched.called(1);
        expect(fetched.captured, ['s-1']);
        verify(
          () => downloadUseCase.downloadChapter(
            mangaId: 's-1',
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        ).called(2);
      });

      // prefetchedChapterIds renders the on-screen chapter rows' spinners;
      // this manga's ids would light up rows that belong to a different
      // series, so they are deliberately not staged.
      test('does not stage the enqueued ids into the screen chapter set', () async {
        downloadCubit = buildCubit();
        stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

        await downloadCubit.downloadManga(manga: similar);

        expect(downloadCubit.state.prefetchedChapterIds, isEmpty);
      });

      // Dedupe still applies — chapterIdsStream is a whole-job-table feed, so
      // this set covers the other manga's chapters too.
      test('skips chapters already sitting in the job queue', () async {
        downloadCubit = buildCubit(
          initialState: MangaDetailScreenState(
            mangaId: 'm-1',
            manga: const Manga(id: 'm-1', source: 'Manga Dex'),
            source: MangaDexSourceExternal(),
            downloadingChapterIds: const {'a'},
          ),
        );
        stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

        final enqueued = await downloadCubit.downloadManga(manga: similar);

        expect(enqueued, 1);
        verify(
          () => downloadUseCase.downloadChapter(
            mangaId: 's-1',
            source: any(named: 'source'),
            chapterId: 'b',
          ),
        ).called(1);
      });

      test('returns 0 without fetching for a manga with no id', () async {
        downloadCubit = buildCubit();

        final enqueued = await downloadCubit.downloadManga(
          manga: const Manga(source: 'Manga Dex'),
        );

        expect(enqueued, 0);
        verifyNever(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        );
        verifyNever(
          () => downloadUseCase.downloadChapter(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        );
      });

      test('returns 0 without fetching when the state carries no source', () async {
        downloadCubit = buildCubit(
          initialState: const MangaDetailScreenState(
            mangaId: 'm-1',
            manga: Manga(id: 'm-1', source: 'Manga Dex'),
          ),
        );

        final enqueued = await downloadCubit.downloadManga(manga: similar);

        expect(enqueued, 0);
        verifyNever(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        );
      });

      // One bulk run at a time, shared with download()/prefetch() — otherwise
      // a second long press re-enqueues the same chapters.
      test('is ignored while another run is already in flight', () async {
        downloadCubit = buildCubit();
        final gate = Completer<List<Chapter>>();
        when(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        ).thenAnswer((_) => gate.future);

        final first = downloadCubit.downloadManga(manga: similar);
        await pumpEventQueue();
        expect(downloadCubit.state.isPrefetchingAll, isTrue);
        final second = await downloadCubit.downloadManga(manga: similar);

        expect(second, 0);

        gate.complete(const [Chapter(id: 'a')]);
        expect(await first, 1);
        expect(downloadCubit.state.isPrefetchingAll, isFalse);
      });
    });

    test('download queues a chapter that is only being prefetched', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(id: 'm-1', source: 'Manga Dex'),
          source: MangaDexSourceExternal(),
          prefetchedChapterIds: const {'a'},
        ),
      );
      stubChapters(const [Chapter(id: 'a')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.all,
      );
      expect(enqueued, 1);
      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: 'm-1',
          source: any(named: 'source'),
          chapterId: 'a',
        ),
      ).called(1);
      verifyZeroInteractions(prefetchChapterUseCase);
    });

    test('downloadChapter queues a chapter that is only being prefetched', () {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          source: MangaDexSourceExternal(),
          prefetchedChapterIds: const {'a'},
        ),
      );

      downloadCubit.downloadChapter(chapterId: 'a');

      verify(
        () => downloadUseCase.downloadChapter(
          mangaId: 'm-1',
          source: any(named: 'source'),
          chapterId: 'a',
        ),
      ).called(1);
      verifyZeroInteractions(prefetchChapterUseCase);
      expect(downloadCubit.state.prefetchedChapterIds, {'a'});
      expect(downloadCubit.state.downloadingChapterIds, {'a'});
    });

    test('download returns 0 when every chapter is downloaded or downloading', () async {
      downloadCubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          source: MangaDexSourceExternal(),
          downloadedChapters: const [Chapter(id: 'a')],
          downloadingChapterIds: const {'b'},
        ),
      );
      stubChapters(const [Chapter(id: 'a'), Chapter(id: 'b')]);

      final enqueued = await downloadCubit.download(
        option: DownloadOption.all,
      );

      expect(enqueued, 0);
      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
    });
  });

  group('request-generation guards (#216)', () {
    late MockGetMangaUseCase getMangaUseCase;
    late MockSearchChapterUseCase searchChapterUseCase;
    late MockSearchMangaUseCase searchMangaUseCase;
    late MangaDetailScreenCubit cubit;

    MangaDetailScreenCubit build() {
      final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
      when(
        () => listenDownloadedChapterUseCase.execute(
          mangaId: any(named: 'mangaId'),
        ),
      ).thenAnswer((_) => const Stream.empty());
      return MangaDetailScreenCubit(
        initialState: MangaDetailScreenState(
          source: MangaDexSourceExternal(),
          mangaId: 'm-1',
          similarMangaParameter: const SearchMangaParameter(
            offset: 0,
            page: 1,
            limit: 20,
          ),
        ),
        getMangaUseCase: getMangaUseCase,
        searchMangaUseCase: searchMangaUseCase,
        searchChapterUseCase: searchChapterUseCase,
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: MockGetAllChapterUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
      );
    }

    setUp(() {
      getMangaUseCase = MockGetMangaUseCase();
      searchChapterUseCase = MockSearchChapterUseCase();
      searchMangaUseCase = MockSearchMangaUseCase();
    });

    test('a superseded chapter page is dropped and the fresh one wins (#216)', () async {
      final gate = Completer<Result<Pagination<Chapter>>>();
      var call = 0;
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async {
        call++;
        if (call == 1) return gate.future;
        return Success(
          Pagination<Chapter>(
            data: const [Chapter(id: 'fresh')],
            hasNextPage: false,
          ),
        );
      });

      cubit = build();
      addTearDown(cubit.close);

      final stale = cubit.initChapter();
      await Future<void>.delayed(Duration.zero);
      await cubit.initChapter();
      gate.complete(
        Success(
          Pagination<Chapter>(
            data: const [Chapter(id: 'stale')],
            hasNextPage: false,
          ),
        ),
      );
      await stale;

      // Without the epoch token the stale page appended after the fresh
      // reset and corrupted the list.
      expect(cubit.state.chapters, const [Chapter(id: 'fresh')]);
      expect(cubit.state.isLoadingChapters, isFalse);
    });

    test('a superseded chapter error is dropped (#216)', () async {
      final gate = Completer<Result<Pagination<Chapter>>>();
      var call = 0;
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async {
        call++;
        if (call == 1) return gate.future;
        return Success(
          Pagination<Chapter>(
            data: const [Chapter(id: 'fresh')],
            hasNextPage: false,
          ),
        );
      });

      cubit = build();
      addTearDown(cubit.close);

      final stale = cubit.initChapter();
      await Future<void>.delayed(Duration.zero);
      await cubit.initChapter();
      gate.complete(Error<Pagination<Chapter>>(Exception('stale failure')));
      await stale;

      expect(cubit.state.chapters, const [Chapter(id: 'fresh')]);
      // The stale error must not overwrite the fresh lane's clean state.
      expect(cubit.state.errorChapters, isNull);
      expect(cubit.state.isLoadingChapters, isFalse);
    });

    test('a similar manga that a later page repeats stays once (#195)', () async {
      final pages = [
        const [Manga(id: 'slider'), Manga(id: 'p1')],
        const [Manga(id: 'slider', author: 'Author'), Manga(id: 'p2')],
      ];
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          Pagination(data: pages.removeAt(0), page: 1, hasNextPage: true),
        ),
      );
      cubit = build();
      addTearDown(cubit.close);

      await cubit.initSimilarManga();
      await cubit.nextSimilarManga();

      expect(cubit.state.similarManga.map((e) => e.id), ['slider', 'p1', 'p2']);
    });

    test('a second nextChapter loads the failed page (#322)', () async {
      final requestedPages = <int?>[];
      final third = Completer<Result<Pagination<Chapter>>>();
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((invocation) async {
        final parameter = invocation.namedArguments[#parameter];
        requestedPages.add(
          (parameter as SourceSearchChapterParameter).parameter.page,
        );
        if (requestedPages.length == 1) {
          return Success(
            Pagination(
              data: const [Chapter(id: 'p1')],
              page: 1,
              hasNextPage: true,
            ),
          );
        }
        if (requestedPages.length == 2) {
          return Error<Pagination<Chapter>>(Exception('page 2 failed'));
        }
        return third.future;
      });
      cubit = build();
      addTearDown(cubit.close);

      await cubit.initChapter();
      await cubit.nextChapter();
      final retry = cubit.nextChapter();
      await pumpEventQueue();
      final errorWhileThirdIsInFlight = cubit.state.errorChapters;
      third.complete(
        Success(
          Pagination(
            data: const [Chapter(id: 'p2')],
            page: 2,
            hasNextPage: false,
          ),
        ),
      );
      await retry;

      expect(requestedPages, [1, 2, 2]);
      expect(errorWhileThirdIsInFlight, isNull);
      expect(cubit.state.chapters.map((e) => e.id), ['p1', 'p2']);
    });

    test('a second nextSimilarManga loads the failed page (#322)', () async {
      final requestedPages = <int?>[];
      final third = Completer<Result<Pagination<Manga>>>();
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((invocation) async {
        final parameter = invocation.namedArguments[#parameter];
        requestedPages.add(
          (parameter as SourceSearchMangaParameter).parameter.page,
        );
        if (requestedPages.length == 1) {
          return Success(
            Pagination(
              data: const [Manga(id: 'p1')],
              page: 1,
              hasNextPage: true,
            ),
          );
        }
        if (requestedPages.length == 2) {
          return Error<Pagination<Manga>>(Exception('page 2 failed'));
        }
        return third.future;
      });
      cubit = build();
      addTearDown(cubit.close);

      await cubit.initSimilarManga();
      await cubit.nextSimilarManga();
      final retry = cubit.nextSimilarManga();
      await pumpEventQueue();
      final errorWhileThirdIsInFlight = cubit.state.errorSimilarManga;
      third.complete(
        Success(
          Pagination(
            data: const [Manga(id: 'p2')],
            page: 2,
            hasNextPage: false,
          ),
        ),
      );
      await retry;

      expect(requestedPages, [1, 2, 2]);
      expect(errorWhileThirdIsInFlight, isNull);
      expect(cubit.state.similarManga.map((e) => e.id), ['p1', 'p2']);
    });

    group('stored chapters without a connection (#385)', () {
      final offline = NetworkException(
        cause: DioException(requestOptions: RequestOptions()),
      );
      late List<Result<Pagination<Chapter>>> answers;
      late List<(int, bool)> requests;

      Pagination<Chapter> page(
        List<String> ids, {
        int number = 1,
        bool hasNextPage = false,
      }) {
        return Pagination(
          data: [for (final id in ids) Chapter(id: id)],
          page: number,
          total: 4,
          hasNextPage: hasNextPage,
        );
      }

      void stubStored(List<String> ids) {
        when(
          () => searchChapterUseCase.stored(
            parameter: any(named: 'parameter'),
          ),
        ).thenAnswer((_) async {
          return Pagination(
            data: [for (final id in ids) Chapter(id: id)],
            total: ids.length,
            hasNextPage: false,
          );
        });
      }

      setUp(() {
        requests = [];
        when(
          () => searchChapterUseCase.clear(parameter: any(named: 'parameter')),
        ).thenAnswer((_) async {});
        when(
          () => searchChapterUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenAnswer((invocation) async {
          final parameter =
              invocation.namedArguments[#parameter]
                  as SourceSearchChapterParameter;
          requests.add((
            parameter.parameter.page,
            invocation.namedArguments[#useCache] as bool,
          ));
          return answers[requests.length - 1];
        });
        cubit = build();
        addTearDown(() => cubit.close());
      });

      test('a failed first page shows them beside the error', () async {
        answers = [Error(offline)];
        stubStored(['c3', 'c2', 'c1']);

        await cubit.initChapter();

        expect(cubit.state.chapters.map((e) => e.id), ['c3', 'c2', 'c1']);
        expect(cubit.state.totalChapter, 3);
        expect(cubit.state.hasNextPageChapter, isFalse);
        expect(cubit.state.showsStoredChapters, isTrue);
        expect(cubit.state.errorChapters, offline);
        expect(cubit.state.isLoadingChapters, isFalse);
      });

      test('a failed next page replaces the list, without doubles', () async {
        answers = [
          Success(page(['c4', 'c3'], hasNextPage: true)),
          Error(offline),
        ];
        stubStored(['c4', 'c3', 'c2', 'c1']);

        await cubit.initChapter();
        await cubit.nextChapter();

        expect(cubit.state.chapters.map((e) => e.id), ['c4', 'c3', 'c2', 'c1']);
        expect(cubit.state.showsStoredChapters, isTrue);
        expect(cubit.state.isPagingNextPageChapter, isFalse);
      });

      test('a failed refresh shows them too', () async {
        answers = [Error(offline)];
        stubStored(['c1']);

        await cubit.initChapter(refresh: true);

        expect(requests, [(1, false)]);
        expect(cubit.state.chapters.map((e) => e.id), ['c1']);
        expect(cubit.state.errorChapters, offline);
      });

      test('a new load ends them', () async {
        answers = [Error(offline), Success(page(['c2', 'c1']))];
        stubStored(['c1']);

        await cubit.initChapter();
        await cubit.initChapter();

        expect(cubit.state.chapters.map((e) => e.id), ['c2', 'c1']);
        expect(cubit.state.showsStoredChapters, isFalse);
        expect(cubit.state.errorChapters, isNull);
      });

      test('without a stored chapter only the error shows', () async {
        answers = [Error(offline)];
        stubStored([]);

        await cubit.initChapter();

        expect(cubit.state.chapters, isEmpty);
        expect(cubit.state.showsStoredChapters, isFalse);
        expect(cubit.state.errorChapters, offline);
      });

      test('a failed read of them keeps the connection error', () async {
        answers = [Error(offline)];
        when(
          () => searchChapterUseCase.stored(
            parameter: any(named: 'parameter'),
          ),
        ).thenAnswer((_) async => throw Exception('database'));

        await cubit.initChapter();

        expect(cubit.state.errorChapters, offline);
        expect(cubit.state.isLoadingChapters, isFalse);
      });

      test('without a stored chapter a failed next page can load again', () async {
        answers = [Success(page(['c4'], hasNextPage: true)), Error(offline)];
        stubStored([]);

        await cubit.initChapter();
        await cubit.nextChapter();

        expect(cubit.state.chapters.map((e) => e.id), ['c4']);
        expect(cubit.state.hasNextPageChapter, isTrue);
      });

      for (final (name, error) in <(String, Exception)>[
        (
          'an HTTP status',
          HttpStatusException(
            statusCode: 500,
            cause: DioException(requestOptions: RequestOptions()),
          ),
        ),
        (
          'a script fault',
          const SourceScriptException(function: 'chapters', message: 'boom'),
        ),
      ]) {
        test('$name shows only the error', () async {
          answers = [Error(error)];

          await cubit.initChapter();

          expect(cubit.state.chapters, isEmpty);
          expect(cubit.state.showsStoredChapters, isFalse);
          expect(cubit.state.errorChapters, error);
          verifyNever(
            () => searchChapterUseCase.stored(
              parameter: any(named: 'parameter'),
            ),
          );
        });
      }

      test('a late stored list does not replace a newer load', () async {
        answers = [Error(offline), Success(page(['new']))];
        final stored = Completer<Pagination<Chapter>>();
        when(
          () => searchChapterUseCase.stored(
            parameter: any(named: 'parameter'),
          ),
        ).thenAnswer((_) => stored.future);

        final first = cubit.initChapter();
        await pumpEventQueue();
        await cubit.initChapter();
        stored.complete(page(['old']));
        await first;

        expect(cubit.state.chapters.map((e) => e.id), ['new']);
        expect(cubit.state.showsStoredChapters, isFalse);
        expect(cubit.state.errorChapters, isNull);
      });
    });

    test('a superseded similar page is dropped (#216)', () async {
      final gate = Completer<Result<Pagination<Manga>>>();
      var call = 0;
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async {
        call++;
        if (call == 1) return gate.future;
        return Success(
          Pagination<Manga>(
            data: const [Manga(id: 'fresh-similar')],
            hasNextPage: false,
          ),
        );
      });

      cubit = build();
      addTearDown(cubit.close);

      final stale = cubit.initSimilarManga();
      await Future<void>.delayed(Duration.zero);
      await cubit.initSimilarManga();
      gate.complete(
        Success(
          Pagination<Manga>(
            data: const [Manga(id: 'stale-similar')],
            hasNextPage: false,
          ),
        ),
      );
      await stale;

      expect(cubit.state.similarManga, const [Manga(id: 'fresh-similar')]);
      expect(cubit.state.isLoadingSimilarManga, isFalse);
    });

    /// Gives every use case an answer: one completer per manga load, in call
    /// order, and one chapter and one similar manga for the searches.
    List<Completer<Result<Manga>>> stubReload() {
      final loads = <Completer<Result<Manga>>>[];
      when(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) {
        final load = Completer<Result<Manga>>();
        loads.add(load);
        return load.future;
      });
      when(
        () => searchChapterUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          Pagination<Chapter>(
            data: const [Chapter(id: 'c-1')],
            hasNextPage: false,
          ),
        ),
      );
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          Pagination<Manga>(
            data: const [Manga(id: 's-1')],
            hasNextPage: false,
          ),
        ),
      );
      return loads;
    }

    final lateAnswers = <String, void Function(Completer<Result<Manga>>)>{
      'a manga': (load) {
        load.complete(Success(const Manga(id: 'm-1', title: 'first')));
      },
      'an error': (load) {
        load.complete(Error<Manga>(Exception('first failed')));
      },
      'a throw': (load) => load.completeError(Exception('first failed')),
    };

    for (final MapEntry(key: name, value: answer) in lateAnswers.entries) {
      test('a late first load changes nothing: $name (#268)', () async {
        final loads = stubReload();
        cubit = build();
        addTearDown(cubit.close);

        final first = cubit.init();
        final second = cubit.init(useCache: false);
        loads[1].complete(Success(const Manga(id: 'm-1', title: 'second')));
        await second;
        final settled = cubit.state;
        expect(settled.manga?.title, 'second');
        expect(settled.errorManga, isNull);
        expect(settled.isLoadingManga, isFalse);

        answer(loads[0]);
        await first;

        expect(cubit.state, settled);
        verify(
          () => searchChapterUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).called(1);
        verify(
          () => searchMangaUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).called(1);
      });
    }

    test('a late first load keeps the spinner of the second (#268)', () async {
      final loads = stubReload();
      cubit = build();
      addTearDown(cubit.close);

      final first = cubit.init();
      final second = cubit.init(useCache: false);
      loads[0].complete(Success(const Manga(id: 'm-1', title: 'first')));
      await first;

      expect(cubit.state.isLoadingManga, isTrue);
      expect(cubit.state.manga, isNull);

      loads[1].complete(Success(const Manga(id: 'm-1', title: 'second')));
      await second;
      expect(cubit.state.isLoadingManga, isFalse);
    });

    test(
      'a failed cache clear shows an error, not a spinner: chapters (#268)',
      () async {
        when(
          () => searchChapterUseCase.clear(parameter: any(named: 'parameter')),
        ).thenAnswer((_) async => throw Exception('clear failed'));
        cubit = build();
        addTearDown(cubit.close);

        await cubit.initChapter(refresh: true);

        expect(cubit.state.isLoadingChapters, isFalse);
        expect(cubit.state.errorChapters.toString(), contains('clear failed'));
      },
    );

    test(
      'a failed cache clear shows an error, not a spinner: similar manga (#268)',
      () async {
        when(
          () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
        ).thenAnswer((_) async => throw Exception('clear failed'));
        cubit = build();
        addTearDown(cubit.close);

        await cubit.initSimilarManga(refresh: true);

        expect(cubit.state.isLoadingSimilarManga, isFalse);
        expect(
          cubit.state.errorSimilarManga.toString(),
          contains('clear failed'),
        );
      },
    );

    test('a replaced refresh does not send its search: chapters (#268)', () async {
      stubReload();
      final clears = [Completer<void>(), Completer<void>()];
      var calls = 0;
      when(
        () => searchChapterUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) => clears[calls++].future);
      cubit = build();
      addTearDown(cubit.close);

      final first = cubit.initChapter(refresh: true);
      final second = cubit.initChapter(refresh: true);
      clears[0].complete();
      await first;
      expect(cubit.state.isLoadingChapters, isTrue);
      clears[1].complete();
      await second;

      expect(cubit.state.chapters, const [Chapter(id: 'c-1')]);
      expect(cubit.state.isLoadingChapters, isFalse);
      verify(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });

    test('a replaced refresh does not send its search: similar manga (#268)', () async {
      stubReload();
      final clears = [Completer<void>(), Completer<void>()];
      var calls = 0;
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) => clears[calls++].future);
      cubit = build();
      addTearDown(cubit.close);

      final first = cubit.initSimilarManga(refresh: true);
      final second = cubit.initSimilarManga(refresh: true);
      clears[0].complete();
      await first;
      expect(cubit.state.isLoadingSimilarManga, isTrue);
      clears[1].complete();
      await second;

      expect(cubit.state.similarManga, const [Manga(id: 's-1')]);
      expect(cubit.state.isLoadingSimilarManga, isFalse);
      verify(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });

    test('a refresh empties the similar list (#268)', () async {
      final pages = [
        const [Manga(id: 's-1'), Manga(id: 's-2')],
        const [Manga(id: 's-3')],
      ];
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          Pagination<Manga>(data: pages.removeAt(0), hasNextPage: false),
        ),
      );
      cubit = build();
      addTearDown(cubit.close);

      await cubit.initSimilarManga();
      expect(cubit.state.similarManga, hasLength(2));

      await cubit.initSimilarManga(refresh: true);

      expect(cubit.state.similarManga, const [Manga(id: 's-3')]);
    });
  });

  group('genre ids (#325)', () {
    const unnamed = [Tag(name: 'Action'), Tag(name: 'Isekai')];
    const genreList = [
      Tag(id: 'action', name: 'ACTION '),
      Tag(id: 'isekai', name: 'Isekai'),
    ];

    late MockGetMangaUseCase getMangaUseCase;
    late MockSearchChapterUseCase searchChapterUseCase;
    late MockSearchMangaUseCase searchMangaUseCase;
    late MockGetTagsUseCase getTagsUseCase;

    /// The subject for a manga that has the genres [tags] on [source].
    MangaDetailScreenCubit build({
      List<Tag> tags = unnamed,
      SourceExternal? source,
    }) {
      final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
      when(
        () => listenDownloadedChapterUseCase.execute(
          mangaId: any(named: 'mangaId'),
        ),
      ).thenAnswer((_) => const Stream.empty());
      final cubit = MangaDetailScreenCubit(
        initialState: MangaDetailScreenState(
          source: source ?? FakeScrapedSourceExternal(),
          mangaId: 'm-1',
          manga: Manga(id: 'm-1', tags: tags),
          similarMangaParameter: const SearchMangaParameter(),
        ),
        getMangaUseCase: getMangaUseCase,
        searchMangaUseCase: searchMangaUseCase,
        searchChapterUseCase: searchChapterUseCase,
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenPrefetchUseCase: mockListenPrefetchUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenReadHistoryUseCase: mockListenReadHistoryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getAllChapterUseCase: MockGetAllChapterUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        getTagsUseCase: getTagsUseCase,
        listenDownloadedChapterUseCase: listenDownloadedChapterUseCase,
      );
      addTearDown(cubit.close);
      return cubit;
    }

    void stubGenreList(Future<Result<List<Tag>>> Function() answer) {
      when(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) => answer());
    }

    /// The genres of each Similar search, in call order.
    List<List<String>?> searchedGenres() {
      final verification = verify(
        () => searchMangaUseCase.execute(
          parameter: captureAny(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      );
      return [
        for (final e in verification.captured)
          (e as SourceSearchMangaParameter).parameter.includedTags,
      ];
    }

    List<String?> genreIds(MangaDetailScreenCubit cubit) {
      return [...?cubit.state.manga?.tags?.map((e) => e.id)];
    }

    setUp(() {
      getMangaUseCase = MockGetMangaUseCase();
      searchChapterUseCase = MockSearchChapterUseCase();
      searchMangaUseCase = MockSearchMangaUseCase();
      getTagsUseCase = MockGetTagsUseCase();
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async =>
            Success(Pagination<Manga>(data: const [], hasNextPage: false)),
      );
    });

    test('genre ids come from the genre list by name', () async {
      stubGenreList(() async => Success(genreList));
      final cubit = build();

      await cubit.initSimilarManga();

      expect(searchedGenres(), [
        ['action', 'isekai'],
      ]);
      expect(genreIds(cubit), ['action', 'isekai']);
    });

    group('the genre list is not loaded', () {
      Future<void> expectNoGenreList(MangaDetailScreenCubit cubit) async {
        await cubit.initSimilarManga();

        verifyNever(
          () => getTagsUseCase.execute(
            source: any(named: 'source'),
            useCache: any(named: 'useCache'),
          ),
        );
      }

      test('when every genre has an id', () async {
        final cubit = build(tags: const [Tag(id: 'action', name: 'Action')]);

        await expectNoGenreList(cubit);

        expect(searchedGenres(), [
          ['action'],
        ]);
      });

      test('when the manga has no genres', () async {
        final cubit = build(tags: const []);

        await expectNoGenreList(cubit);

        expect(searchedGenres(), [isEmpty]);
      });

      test('when the source cannot filter by genre', () async {
        final cubit = build(
          source: FakeScrapedSourceExternal(filters: const SourceFilters()),
        );

        await expectNoGenreList(cubit);

        expect(searchedGenres(), [isEmpty]);
      });
    });

    /// The `useCache` of each genre list request, in call order.
    List<bool> genreListRequests() {
      final verification = verify(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: captureAny(named: 'useCache'),
        ),
      );
      return verification.captured.cast<bool>();
    }

    /// Answers the genre list requests with [answers], in call order.
    void stubGenreLists(List<Result<List<Tag>>> answers) {
      var call = 0;
      stubGenreList(() async => answers[call++]);
    }

    const partList = [Tag(id: 'action', name: 'Action')];

    test('Manga Dex genres get their ids too', () async {
      stubGenreList(() async => Success(genreList));
      final cubit = build(source: MangaDexSourceExternal());

      await cubit.initSimilarManga();

      expect(genreIds(cubit), ['action', 'isekai']);
    });

    test('a comma at the end of a stored name is ignored', () async {
      stubGenreList(() async => Success(genreList));
      final cubit = build(
        tags: const [Tag(name: 'Action,'), Tag(name: 'Isekai')],
      );

      await cubit.initSimilarManga();

      expect(genreIds(cubit), ['action', 'isekai']);
    });

    test('a list row without an id does not hide the id', () async {
      stubGenreList(
        () async => Success(const [...genreList, Tag(name: 'Action,')]),
      );
      final cubit = build();

      await cubit.initSimilarManga();

      expect(genreIds(cubit), ['action', 'isekai']);
    });

    test('a list that misses a genre is asked again without cache', () async {
      stubGenreLists([Success(partList), Success(genreList)]);
      final cubit = build();

      await cubit.initSimilarManga();

      expect(genreListRequests(), [true, false]);
      expect(genreIds(cubit), ['action', 'isekai']);
      expect(searchedGenres(), [
        ['action', 'isekai'],
      ]);
    });

    test('a failed second request keeps the ids of the first', () async {
      stubGenreLists([
        Success(partList),
        Error<List<Tag>>(Exception('no genre list')),
      ]);
      final cubit = build();

      await cubit.initSimilarManga();

      expect(genreListRequests(), [true, false]);
      expect(genreIds(cubit), ['action', null]);
      expect(cubit.state.errorSimilarManga, isNull);
    });

    test('a closed screen does not ask for the genre list again', () async {
      final gate = Completer<Result<List<Tag>>>();
      stubGenreList(() => gate.future);
      final cubit = build();

      final done = cubit.initSimilarManga();
      await cubit.close();
      gate.complete(Success(partList));
      await done;

      expect(genreListRequests(), [true]);
    });

    test('a replaced call does not ask for the genre list again', () async {
      final gates = [
        Completer<Result<List<Tag>>>(),
        Completer<Result<List<Tag>>>(),
      ];
      var call = 0;
      stubGenreList(() async {
        return call < gates.length
            ? gates[call++].future
            : Success(genreList);
      });
      final cubit = build();

      final first = cubit.initSimilarManga();
      final second = cubit.initSimilarManga();
      gates[0].complete(Success(partList));
      await first;

      expect(genreListRequests(), [true, true]);

      gates[1].complete(Success(genreList));
      await second;
    });

    test('a refresh asks for the genre list without cache, once', () async {
      stubGenreList(() async => Success(partList));
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      final cubit = build();

      await cubit.initSimilarManga(refresh: true);

      expect(genreListRequests(), [false]);
    });

    group('the genres that Similar asks for', () {
      const known = [
        Tag(name: 'Unknown'),
        Tag(id: 'action', name: 'Action'),
        Tag(id: 'isekai', name: 'Isekai'),
      ];

      Future<void> expectSearch(
        SourceFilters? filters,
        List<String> genres,
      ) async {
        stubGenreList(() async => Success(genreList));
        final cubit = build(
          tags: known,
          source: FakeScrapedSourceExternal(filters: filters),
        );

        await cubit.initSimilarManga();

        expect(searchedGenres(), [genres]);
      }

      test('the first genre when the source declares filters', () async {
        await expectSearch(
          const SourceFilters(genres: SourceGenreChoice.many),
          ['action'],
        );
      });

      test('the first genre also when the source has genre modes', () async {
        await expectSearch(
          const SourceFilters(
            genres: SourceGenreChoice.many,
            genreModes: true,
          ),
          ['action'],
        );
      });

      test('all genres when the source declares no filters', () async {
        await expectSearch(null, ['action', 'isekai']);
      });
    });

    test('a failed genre list still loads Similar', () async {
      stubGenreList(() async => Error<List<Tag>>(Exception('no genre list')));
      final cubit = build();

      await cubit.initSimilarManga();

      expect(searchedGenres(), [isEmpty]);
      expect(cubit.state.errorSimilarManga, isNull);
      expect(genreIds(cubit), [null, null]);
      verify(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });

    test('chapters do not wait for the genre list', () async {
      final gate = Completer<Result<List<Tag>>>();
      stubGenreList(() => gate.future);
      when(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(const Manga(id: 'm-1', tags: unnamed)),
      );
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          Pagination<Chapter>(
            data: const [Chapter(id: 'c-1')],
            hasNextPage: false,
          ),
        ),
      );
      final cubit = build();

      final done = cubit.init();
      await pumpEventQueue();

      expect(cubit.state.chapters, const [Chapter(id: 'c-1')]);
      expect(cubit.state.isLoadingChapters, isFalse);
      expect(cubit.state.isLoadingSimilarManga, isTrue);

      gate.complete(Success(genreList));
      await done;

      expect(cubit.state.isLoadingSimilarManga, isFalse);
    });

    test('a late genre list starts no old search', () async {
      final gates = [
        Completer<Result<List<Tag>>>(),
        Completer<Result<List<Tag>>>(),
      ];
      var call = 0;
      stubGenreList(() => gates[call++].future);
      final cubit = build();

      final first = cubit.initSimilarManga();
      final second = cubit.initSimilarManga();
      gates[1].complete(Success(genreList));
      await second;
      gates[0].complete(Success(genreList));
      await first;

      expect(searchedGenres(), [
        ['action', 'isekai'],
      ]);
      expect(cubit.state.isLoadingSimilarManga, isFalse);
    });
  });
}
