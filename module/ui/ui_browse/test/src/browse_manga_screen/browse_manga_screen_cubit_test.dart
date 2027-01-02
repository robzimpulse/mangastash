// Tests for BrowseMangaScreenCubit.recrawl: the built-in MangaDex source has
// no scraping hooks (they throw UnimplementedError by design), so recrawl
// must open the url without touching the source; scraped sources likewise
// just open the url (cached script results are evicted by RecrawlUseCase,
// issue #115). Also covers paging and request order (#122, #123), the library
// guard (#127), download (#119) and failed tags (#268).
//
// Run with: fvm flutter test test/src/browse_manga_screen/browse_manga_screen_cubit_test.dart
import 'dart:async';

import 'package:core_analytics/core_analytics.dart' show LogEntryModel;
import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import 'package:ui_browse/src/browse_manga_screen/browse_manga_screen_cubit.dart';
import 'package:ui_browse/src/browse_manga_screen/browse_manga_screen_state.dart';
import 'package:ui_browse/src/util/library_failure.dart';

import '../../mock/mock.dart';

class _FakeBuildContext extends Fake implements BuildContext {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeBuildContext());
    registerFallbackValue(const Manga());
    registerFallbackValue(
      const SourceSearchMangaParameter(source: '', parameter: SearchMangaParameter()),
    );
    registerFallbackValue(MangaDexSourceExternal());
  });

  group('library failures (#286)', () {
    const manga = Manga(id: 'm-1', source: 'Manga Dex');
    final error = Exception('write failed');
    final failedAdd = LibraryFailure(isRemoving: false, error: error);
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late MockRemoveFromLibraryUseCase removeFromLibraryUseCase;
    late BrowseMangaScreenCubit cubit;

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      removeFromLibraryUseCase = MockRemoveFromLibraryUseCase();
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      when(
        () => removeFromLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Error<bool>(error));
      cubit = BrowseMangaScreenCubit(
        initialState: BrowseMangaScreenState(source: MangaDexSourceExternal()),
        searchMangaUseCase: MockSearchMangaUseCase(),
        addToLibraryUseCase: addToLibraryUseCase,
        removeFromLibraryUseCase: removeFromLibraryUseCase,
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        logBox: mockLogBox(),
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
    final getTagsUseCase = MockGetTagsUseCase();
    when(
      () => getTagsUseCase.execute(source: any(named: 'source'), useCache: any(named: 'useCache')),
    ).thenAnswer(
      (_) async => Error<List<Tag>>(Exception('stubbed off in test')),
    );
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

    final cubit = BrowseMangaScreenCubit(
      initialState: BrowseMangaScreenState(
        source: MangaDexSourceExternal(),
      ),
      searchMangaUseCase: searchMangaUseCase,
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getTagsUseCase: getTagsUseCase,
      recrawlUseCase: recrawlUseCase,
      logBox: mockLogBox(),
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
    final getTagsUseCase = MockGetTagsUseCase();
    when(
      () => getTagsUseCase.execute(
        source: any(named: 'source'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Error<List<Tag>>(Exception('offline')));

    final cubit = BrowseMangaScreenCubit(
      initialState: BrowseMangaScreenState(source: MangaDexSourceExternal()),
      searchMangaUseCase: searchMangaUseCase,
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getTagsUseCase: getTagsUseCase,
      recrawlUseCase: recrawlUseCase,
      logBox: mockLogBox(),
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
    final getTagsUseCase = MockGetTagsUseCase();
    when(
      () => getTagsUseCase.execute(
        source: any(named: 'source'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer(
      (_) async => Error<List<Tag>>(Exception('stubbed off in test')),
    );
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

    final cubit = BrowseMangaScreenCubit(
      initialState: BrowseMangaScreenState(
        source: FakeScrapedSourceExternal(),
      ),
      searchMangaUseCase: searchMangaUseCase,
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      getTagsUseCase: getTagsUseCase,
      recrawlUseCase: recrawlUseCase,
      logBox: mockLogBox(),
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

  group('BrowseMangaScreenCubit.init/next (issues #122 & #123)', () {
    late MockSearchMangaUseCase searchMangaUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late BrowseMangaScreenCubit cubit;

    setUp(() {
      searchMangaUseCase = MockSearchMangaUseCase();
      prefetchChapterUseCase = MockPrefetchChapterUseCase();
      final getTagsUseCase = MockGetTagsUseCase();
      when(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Error<List<Tag>>(Exception('stubbed off in test')),
      );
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

      cubit = BrowseMangaScreenCubit(
        initialState: BrowseMangaScreenState(
          source: MangaDexSourceExternal(),
        ),
        searchMangaUseCase: searchMangaUseCase,
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: mockDownloadUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getTagsUseCase: getTagsUseCase,
        recrawlUseCase: MockRecrawlUseCase(),
        logBox: mockLogBox(),
      );
      addTearDown(cubit.close);
    });

    // Re-stubs execute to hand out one completer per call, in call order.
    List<Completer<Result<Pagination<Manga>>>> completeInCallOrder() {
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
      return responses;
    }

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
      'next is refused while init is still loading (review on #160)',
      () async {
        // A completed load leaves hasNextPage true; pull-to-refresh (init)
        // starts and next() fires before it lands — both would share one
        // epoch, append twice and advance the page by +2.
        final responses = completeInCallOrder();
        final warmup = cubit.init();
        await pumpEventQueue();
        responses[0].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'p1')],
              page: 1,
              limit: 20,
              total: 60,
              hasNextPage: true,
            ),
          ),
        );
        await warmup;
        expect(cubit.state.hasNextPage, isTrue);

        final init = cubit.init();
        await pumpEventQueue();
        expect(responses, hasLength(2));

        cubit.next(); // same epoch as the in-flight init — must not run
        await pumpEventQueue();

        expect(cubit.state.isPagingNextPage, isFalse);
        expect(responses, hasLength(2));

        responses[1].complete(
          Success(
            Pagination(
              data: const [],
              page: 1,
              limit: 20,
              total: 0,
              hasNextPage: false,
            ),
          ),
        );
        await init;
      },
    );

    test(
      'drops a stale init response superseded by a newer init (#123)',
      () async {
        final responses = completeInCallOrder();

        final first = cubit.init();
        await pumpEventQueue();
        final second = cubit.init();
        await pumpEventQueue();
        expect(responses, hasLength(2));

        // The newer fetch lands first…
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
        expect(cubit.state.mangas, const [Manga(id: 'fresh')]);

        // …then the stale one lands last and must be dropped instead of
        // overwriting the newer results and advancing the parameter.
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

    test(
      'drops a pending next() response when a newer init supersedes it (#123)',
      () async {
        final responses = completeInCallOrder();

        final firstInit = cubit.init();
        await pumpEventQueue();
        responses[0].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'page-one')],
              page: 1,
              limit: 20,
              total: 60,
              hasNextPage: true,
            ),
          ),
        );
        await pumpEventQueue();
        expect(cubit.state.hasNextPage, isTrue);

        final next = cubit.next();
        await pumpEventQueue();
        expect(cubit.state.isPagingNextPage, isTrue);

        final secondInit = cubit.init();
        await pumpEventQueue();

        // next()'s response lands after the newer init started — stale.
        responses[1].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'next-page')],
              page: 2,
              limit: 20,
              total: 60,
            ),
          ),
        );
        await pumpEventQueue();

        expect(cubit.state.mangas, isEmpty);
        expect(cubit.state.isPagingNextPage, isFalse);

        responses[2].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'fresh')],
              page: 1,
              limit: 20,
              total: 40,
            ),
          ),
        );
        await pumpEventQueue();

        expect(cubit.state.mangas, const [Manga(id: 'fresh')]);
        expect(cubit.state.isLoading, isFalse);

        await Future.wait([firstInit, next, secondInit]);
      },
    );

    test(
      "an older init's completion does not clear a newer init's loading state (#123)",
      () async {
        final responses = completeInCallOrder();

        final first = cubit.init();
        await pumpEventQueue();
        final second = cubit.init();
        await pumpEventQueue();
        expect(cubit.state.isLoading, isTrue);

        // The older fetch lands while the newer one is still in flight.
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

        expect(cubit.state.isLoading, isTrue);
        expect(cubit.state.mangas, isEmpty);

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

        expect(cubit.state.isLoading, isFalse);
        expect(cubit.state.mangas, const [Manga(id: 'fresh')]);

        await Future.wait([first, second]);
      },
    );

    test(
      "a stale next()'s finally must not clear a newer next()'s paging flag (review on #160)",
      () async {
        final responses = completeInCallOrder();

        final warmup = cubit.init();
        await pumpEventQueue();
        responses[0].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'p1')],
              page: 1,
              limit: 20,
              total: 60,
              hasNextPage: true,
            ),
          ),
        );
        await warmup;

        // next #1 starts, then init #2 supersedes (its opening emit
        // reclaims the paging flag, as it now must).
        final staleNext = cubit.next();
        await pumpEventQueue();
        expect(cubit.state.isPagingNextPage, isTrue);

        final init = cubit.init();
        await pumpEventQueue();
        responses[2].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'fresh')],
              page: 1,
              limit: 20,
              total: 60,
              hasNextPage: true,
            ),
          ),
        );
        await init;

        // next #2 belongs to the new epoch and is legitimately in flight.
        final activeNext = cubit.next();
        await pumpEventQueue();
        expect(responses, hasLength(4));
        expect(cubit.state.isPagingNextPage, isTrue);

        // The stale next #1's fetch lands LAST — its finally must not clear
        // the active next #2's flag.
        responses[1].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'stale')],
              page: 2,
              limit: 20,
              total: 60,
            ),
          ),
        );
        await pumpEventQueue();

        expect(cubit.state.isPagingNextPage, isTrue);
        expect(cubit.state.mangas, const [Manga(id: 'fresh')]);

        responses[3].complete(
          Success(
            Pagination(
              data: const [Manga(id: 'p2')],
              page: 2,
              limit: 20,
              total: 60,
            ),
          ),
        );
        await Future.wait([staleNext, activeNext]);

        expect(cubit.state.isPagingNextPage, isFalse);
        expect(cubit.state.mangas, const [Manga(id: 'fresh'), Manga(id: 'p2')]);
      },
    );
  });

  // An entry with `error` becomes a crash report, so only the throw has one:
  // an `Error` result is an expected failure, such as no network.
  final failedTags = <String, (Future<Result<List<Tag>>> Function(), bool)>{
    'an error': (
      () async => Error<List<Tag>>(Exception('tags failed')),
      false,
    ),
    'a throw': (() async => throw Exception('tags failed'), true),
  };

  for (final MapEntry(key: name, value: (answer, isReported))
      in failedTags.entries) {
    test('failed tags keep the grid: $name (#268)', () async {
      final searchMangaUseCase = MockSearchMangaUseCase();
      final getTagsUseCase = MockGetTagsUseCase();
      final logBox = mockLogBox();
      when(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) => answer());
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
          Pagination<Manga>(data: const [Manga(id: 'm-1')], total: 1),
        ),
      );
      final cubit = BrowseMangaScreenCubit(
        initialState: BrowseMangaScreenState(source: MangaDexSourceExternal()),
        searchMangaUseCase: searchMangaUseCase,
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getTagsUseCase: getTagsUseCase,
        recrawlUseCase: MockRecrawlUseCase(),
        logBox: logBox,
      );
      addTearDown(cubit.close);

      await cubit.init();

      expect(cubit.state.error, isNull);
      expect(cubit.state.mangas, const [Manga(id: 'm-1')]);
      expect(cubit.state.tags, isEmpty);
      final entry = logBox.storage.liveStorage.data.single as LogEntryModel;
      expect(
        entry.error,
        isReported ? contains('tags failed') : isNull,
      );
      expect(
        entry.extra?['error'],
        isReported ? isNull : contains('tags failed'),
      );

      await cubit.init(refresh: true);

      verify(
        () => getTagsUseCase.execute(
          source: any(named: 'source'),
          useCache: false,
        ),
      ).called(1);
    });
  }

  // Issue #127: the favorite toggle branches on a snapshot of
  // libraryMangaIds while the use case is async — two quick taps both read
  // "not in library" and double-execute. addToLibrary must no-op while the
  // same manga's toggle is already in flight.
  group('addToLibrary in-flight guard (#127)', () {
    late MockAddToLibraryUseCase addToLibraryUseCase;
    late BrowseMangaScreenCubit guardCubit;

    setUp(() {
      addToLibraryUseCase = MockAddToLibraryUseCase();
      guardCubit = BrowseMangaScreenCubit(
        initialState: BrowseMangaScreenState(
          source: MangaDexSourceExternal(),
        ),
        searchMangaUseCase: MockSearchMangaUseCase(),
        addToLibraryUseCase: addToLibraryUseCase,
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        prefetchMangaUseCase: MockPrefetchMangaUseCase(),
        listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
        prefetchChapterUseCase: MockPrefetchChapterUseCase(),
        downloadUseCase: mockDownloadUseCase(),
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        logBox: mockLogBox(),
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

    test('the guard clears once the toggle completes', () async {
      when(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).thenAnswer((_) async => Success<bool>(true));

      const manga = Manga(id: 'm-1', source: 'Manga Dex');
      await guardCubit.addToLibrary(manga: manga);
      await guardCubit.addToLibrary(manga: manga);

      verify(
        () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
      ).called(2);
    });
  });

  // Issue #321: Download queues the manga record and one download job for the
  // chapter list, and saves the pages in the image storage. It resolves the
  // source by name, because Manga.source holds the source *name*, not the
  // SourceExternal the use cases take. A title that is already in the job queue
  // is not skipped: it can be there for a prefetch only.
  group('BrowseMangaScreenCubit.download (#321)', () {
    late MockPrefetchMangaUseCase prefetchMangaUseCase;
    late MockPrefetchChapterUseCase prefetchChapterUseCase;
    late MockDownloadUseCase downloadUseCase;
    late BrowseMangaScreenCubit downloadCubit;

    BrowseMangaScreenCubit buildCubit({
      ListenPrefetchUseCase? listenPrefetch,
    }) {
      return BrowseMangaScreenCubit(
        initialState: BrowseMangaScreenState(
          source: MangaDexSourceExternal(),
        ),
        searchMangaUseCase: MockSearchMangaUseCase(),
        addToLibraryUseCase: MockAddToLibraryUseCase(),
        removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
        listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
        prefetchMangaUseCase: prefetchMangaUseCase,
        listenPrefetchMangaUseCase:
            listenPrefetch ?? mockListenPrefetchUseCase(),
        prefetchChapterUseCase: prefetchChapterUseCase,
        downloadUseCase: downloadUseCase,
        listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
        getTagsUseCase: MockGetTagsUseCase(),
        recrawlUseCase: MockRecrawlUseCase(),
        logBox: mockLogBox(),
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
