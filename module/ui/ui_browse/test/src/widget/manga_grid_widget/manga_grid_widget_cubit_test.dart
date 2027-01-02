// Tests for MangaGridWidgetCubit.recrawl: the built-in MangaDex source has
// no scraping hooks (they throw UnimplementedError by design), so recrawl
// must open the url without touching the source; scraped sources likewise
// just open the url (cached script results are evicted by RecrawlUseCase,
// issue #115). Also covers paging and request order (#122, #123) and the parent
// screen's updates (#268).
//
// Run with: fvm flutter test test/src/widget/manga_grid_widget/manga_grid_widget_cubit_test.dart
import 'dart:async';

import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import 'package:ui_browse/src/search_manga_screen/search_manga_screen_cubit.dart';
import 'package:ui_browse/src/util/library_failure.dart';
import 'package:ui_browse/src/widget/manga_grid_widget/manga_grid_widget_cubit.dart';
import 'package:ui_browse/src/widget/manga_grid_widget/manga_grid_widget_state.dart';

import '../../../mock/mock.dart';

class _FakeBuildContext extends Fake implements BuildContext {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeBuildContext());
    registerFallbackValue(const Manga());
    registerFallbackValue(MangaDexSourceExternal());
    registerFallbackValue(
      const SourceSearchMangaParameter(source: '', parameter: SearchMangaParameter()),
    );
  });

  group('library failures (#286)', () {
    const manga = Manga(id: 'm-1', source: 'Manga Dex');
    final error = Exception('write failed');
    final failedAdd = LibraryFailure(isRemoving: false, error: error);
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late MockRemoveFromLibraryUseCase removeFromLibraryUseCase;
    late MangaGridWidgetCubit cubit;

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      removeFromLibraryUseCase = MockRemoveFromLibraryUseCase();
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      when(
        () => removeFromLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      cubit = MangaGridWidgetCubit(
        parentCubit: mockSearchMangaScreenCubit(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        removeFromLibraryUseCase: removeFromLibraryUseCase,
        addToLibraryUseCase: addToLibraryUseCase,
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
      () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
    ).thenAnswer((_) async {});
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer(
      (_) async => Error<Pagination<Manga>>(Exception('stubbed off in test')),
    );
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaGridWidgetCubit(
      initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
      parentCubit: mockSearchMangaScreenCubit(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      recrawlUseCase: recrawlUseCase,
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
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
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
    ).thenAnswer((_) async {});
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Error<Pagination<Manga>>(Exception('offline')));

    final cubit = MangaGridWidgetCubit(
      initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
      parentCubit: mockSearchMangaScreenCubit(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      recrawlUseCase: recrawlUseCase,
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
    );
    addTearDown(cubit.close);

    final recrawl = cubit.recrawl(
      context: _FakeBuildContext(),
      url: 'https://host/page',
    );
    await cubit.close();
    visit.complete();
    await recrawl;

    verifyZeroInteractions(searchMangaUseCase);
  });

  test('recrawl opens the url for a scraped source', () async {
    final recrawlUseCase = MockRecrawlUseCase();
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
    ).thenAnswer((_) async {});
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer(
      (_) async => Error<Pagination<Manga>>(Exception('stubbed off in test')),
    );
    when(
      () => recrawlUseCase.execute(
        context: any(named: 'context'),
        url: any(named: 'url'),
      ),
    ).thenAnswer((_) async {});

    final cubit = MangaGridWidgetCubit(
      initialState: MangaGridWidgetState(source: FakeScrapedSourceExternal()),
      parentCubit: mockSearchMangaScreenCubit(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      recrawlUseCase: recrawlUseCase,
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
    );
    addTearDown(cubit.close);

    cubit.recrawl(context: _FakeBuildContext(), url: 'https://scraped.example.com/browse');
    await pumpEventQueue();

    final verification = verify(
      () => recrawlUseCase.execute(
        context: captureAny(named: 'context'),
        url: captureAny(named: 'url'),
      ),
    );
    verification.called(1);
    expect(verification.captured[1], 'https://scraped.example.com/browse');
  });

  test('a source change does not search again (#268)', () async {
    final sources = BehaviorSubject<List<SourceExternal>>.seeded([
      MangaDexSourceExternal(),
    ]);
    addTearDown(sources.close);
    final listenSourcesUseCase = MockListenSourcesUseCase();
    when(
      () => listenSourcesUseCase.sourceStateStream,
    ).thenAnswer((_) => sources);
    final parent = SearchMangaScreenCubit(
      listenSourceUseCase: listenSourcesUseCase,
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
    );
    addTearDown(parent.close);
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Success(Pagination<Manga>(data: const [])));
    final cubit = MangaGridWidgetCubit(
      initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
      parentCubit: parent,
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      searchMangaUseCase: searchMangaUseCase,
      recrawlUseCase: MockRecrawlUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      addToLibraryUseCase: MockAddToLibraryUseCase(),
    );
    addTearDown(cubit.close);
    await pumpEventQueue();

    sources.add([MangaDexSourceExternal(), FakeScrapedSourceExternal()]);
    await pumpEventQueue();

    expect(parent.state.sources, hasLength(2));
    verifyNever(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    );

    parent.set(keyword: 'solo');
    await pumpEventQueue();

    final verification = verify(
      () => searchMangaUseCase.execute(
        parameter: captureAny(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    );
    verification.called(1);
    final searched = verification.captured.single as SourceSearchMangaParameter;
    expect(searched.parameter.title, 'solo');
  });

  group('MangaGridWidgetCubit.init/next (issues #122 & #123)', () {
    late MockSearchMangaUseCase searchMangaUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late MangaGridWidgetCubit cubit;

    setUp(() {
      searchMangaUseCase = MockSearchMangaUseCase();
      prefetchChapterUseCase = MockPrefetchChapterUseCase();
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Error<Pagination<Manga>>(Exception('stubbed off in test')),
      );

      cubit = MangaGridWidgetCubit(
        initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
        parentCubit: mockSearchMangaScreenCubit(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        searchMangaUseCase: searchMangaUseCase,
        recrawlUseCase: MockRecrawlUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: mockDownloadUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        addToLibraryUseCase: MockAddToLibraryUseCase(),
      );
      addTearDown(cubit.close);
    });

    test(
      'init resets isLoading and emits an error when the search throws (#122)',
      () async {
        when(
          () => searchMangaUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenThrow(Exception('corrupt cache escaped the use case'));

        await cubit.init();

        expect(cubit.state.isLoading, isFalse);
        expect(cubit.state.error, isA<Exception>());
      },
    );

    test('a manga that a later page repeats stays once (#195)', () async {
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
      cubit.emit(cubit.state.copyWith(libraryMangaIds: {'slider'}));

      await cubit.init();
      await cubit.next();

      expect(cubit.state.mangas.map((e) => e.id), ['slider', 'p1', 'p2']);
      // One set of chapter jobs, not one for each page.
      verify(
        () => prefetchChapterUseCase.prefetchChapters(
          mangaId: 'slider',
          source: any(named: 'source'),
        ),
      ).called(1);
    });

    test('a second next loads the failed page (#322)', () async {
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

      await cubit.init();
      await cubit.next();
      final retry = cubit.next();
      await pumpEventQueue();
      final errorWhileThirdIsInFlight = cubit.state.error;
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
      expect(cubit.state.mangas.map((e) => e.id), ['p1', 'p2']);
    });

    test('next resets isPagingNextPage when the fetch throws (#122)', () async {
      cubit.emit(cubit.state.copyWith(hasNextPage: true));
      when(
        () => searchMangaUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenThrow(Exception('fetch failed'));

      await cubit.next();

      expect(cubit.state.isPagingNextPage, isFalse);
      expect(cubit.state.error, isA<Exception>());
    });

    test(
      'drops a stale init response superseded by a newer init (#123)',
      () async {
        final responses = <Completer<Result<Pagination<Manga>>>>[];
        when(
          () => searchMangaUseCase.execute(
            parameter: any(named: 'parameter'),
            useCache: any(named: 'useCache'),
          ),
        ).thenAnswer((_) {
          final response = Completer<Result<Pagination<Manga>>>();
          responses.add(response);
          return response.future;
        });

        final first = cubit.init();
        await pumpEventQueue();
        final second = cubit.init();
        await pumpEventQueue();
        expect(responses, hasLength(2));

        responses[1].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'fresh')],
              page: 7,
              limit: 20,
              total: 40,
            ),
          ),
        );
        await pumpEventQueue();

        responses[0].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'stale')],
              page: 5,
              limit: 20,
              total: 40,
            ),
          ),
        );
        await pumpEventQueue();

        expect(cubit.state.mangas, const [Manga(id: 'fresh')]);
        expect(cubit.state.parameter.page, 8);

        await Future.wait([first, second]);
        expect(cubit.state.isLoading, isFalse);
      },
    );
  });

  // Issue #127: same double-tap race as the browse screen — the favorite
  // toggle must no-op while the same manga's toggle is already in flight.
  group('addToLibrary in-flight guard (#127)', () {
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late MangaGridWidgetCubit guardCubit;

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      guardCubit = MangaGridWidgetCubit(
        initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
        parentCubit: mockSearchMangaScreenCubit(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        addToLibraryUseCase: addToLibraryUseCase,
      );
      addTearDown(guardCubit.close);
    });

    test('a second tap while the first is pending is ignored', () async {
      final gate = Completer<Result<bool>>();
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) => gate.future);

      const manga = Manga(id: 'm-1', source: 'Manga Dex');
      final first = guardCubit.addToLibrary(manga: manga);
      await pumpEventQueue();
      final second = guardCubit.addToLibrary(manga: manga);
      await pumpEventQueue();

      verify(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).called(1);

      gate.complete(Success<bool>(true));
      await Future.wait([first, second]);
    });
  });

  // Issue #321: Download queues the manga record and one download job for the
  // chapter list, and saves the pages in the image storage. It resolves the
  // source by name, because Manga.source holds the source *name*, not the
  // SourceExternal the use cases take. A title that is already in the job queue
  // is not skipped: it can be there for a prefetch only.
  group('MangaGridWidgetCubit.download (#321)', () {
    late MockPrefetchMangaUseCase prefetchMangaUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late MockDownloadUseCase downloadUseCase;
    late MangaGridWidgetCubit downloadCubit;

    MangaGridWidgetCubit buildCubit({
      ListenPrefetchUseCase? listenPrefetch,
    }) {
      return MangaGridWidgetCubit(
        initialState: MangaGridWidgetState(source: MangaDexSourceExternal()),
        parentCubit: mockSearchMangaScreenCubit(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        listenPrefetchMangaUseCase:
            listenPrefetch ?? mockListenPrefetchUseCase(),
        searchMangaUseCase: MockSearchMangaUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        prefetchMangaUseCase: prefetchMangaUseCase,
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: downloadUseCase,
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        addToLibraryUseCase: MockAddToLibraryUseCase(),
      );
    }

    setUp(() {
      prefetchMangaUseCase = MockPrefetchMangaUseCase();
      prefetchChapterUseCase = MockPrefetchChapterUseCase();
      downloadUseCase = mockDownloadUseCase();
      downloadCubit = buildCubit();
      addTearDown(downloadCubit.close);
    });

    void expectQueued(String mangaId) {
      final mangaVerification = verify(
        () => prefetchMangaUseCase.prefetchManga(
          mangaId: mangaId,
          source: captureAny(named: 'source'),
        ),
      );
      mangaVerification.called(1);
      expect(mangaVerification.captured[0], isA<MangaDexSourceExternal>());
      final downloadVerification = verify(
        () => downloadUseCase.downloadManga(
          mangaId: mangaId,
          source: captureAny(named: 'source'),
        ),
      );
      downloadVerification.called(1);
      expect(downloadVerification.captured[0], isA<MangaDexSourceExternal>());
      verifyZeroInteractions(prefetchChapterUseCase);
    }

    test('download queues the details and all chapters', () {
      downloadCubit.download(
        manga: const Manga(id: 'm-1', source: 'Manga Dex'),
      );

      expectQueued('m-1');
      expect(downloadCubit.state.prefetchedMangaIds, {'m-1'});
    });

    test('download queues the details and all chapters when prefetchedMangaIds already holds the title', () async {
      final listenPrefetch = MockListenPrefetchUseCase();
      when(
        () => listenPrefetch.mangaIdsStream,
      ).thenAnswer((_) => BehaviorSubject<Set<String>>.seeded({'m-1'}));
      downloadCubit = buildCubit(listenPrefetch: listenPrefetch);
      addTearDown(downloadCubit.close);
      await pumpEventQueue();
      expect(downloadCubit.state.prefetchedMangaIds, {'m-1'});

      downloadCubit.download(
        manga: const Manga(id: 'm-1', source: 'Manga Dex'),
      );

      expectQueued('m-1');
    });

    test('download enqueues nothing for an unknown source or a missing id', () {
      downloadCubit.download(
        manga: const Manga(id: 'm-1', source: 'Manga Dex'),
      );
      downloadCubit.download(
        manga: const Manga(id: 'm-2', source: 'Removed Source'),
      );
      downloadCubit.download(manga: const Manga(source: 'Manga Dex'));

      final mangaVerification = verify(
        () => prefetchMangaUseCase.prefetchManga(
          mangaId: captureAny(named: 'mangaId'),
          source: any(named: 'source'),
        ),
      );
      mangaVerification.called(1);
      expect(mangaVerification.captured, ['m-1']);
      final downloadVerification = verify(
        () => downloadUseCase.downloadManga(
          mangaId: captureAny(named: 'mangaId'),
          source: any(named: 'source'),
        ),
      );
      downloadVerification.called(1);
      expect(downloadVerification.captured, ['m-1']);
    });
  });
}
