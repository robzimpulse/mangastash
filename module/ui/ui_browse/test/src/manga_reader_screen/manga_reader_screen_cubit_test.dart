// Tests for MangaReaderScreenCubit.recrawl: the built-in MangaDex source has
// no scraping hooks (they throw UnimplementedError by design), so recrawl
// must open the url without touching the source; scraped sources likewise
// just open the url (cached script results are evicted by RecrawlUseCase,
// issue #115). Also covers the loading flags (#215), a late first load, a
// failed neighbour prefetch (#268) or lookup (#368), and when close() marks the
// chapter as read (#324).
//
// Run with: fvm flutter test test/src/manga_reader_screen/manga_reader_screen_cubit_test.dart
import 'dart:async';

import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/testing.dart';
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
    final getChapterUseCase = MockGetChapterUseCase();
    when(
      () => getChapterUseCase.execute(
        chapterId: any(named: 'chapterId'),
        mangaId: any(named: 'mangaId'),
        source: any(named: 'source'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Success(const Chapter(id: 'c-1')));
    final getNeighbourChapterUseCase = MockGetNeighbourChapterUseCase();
    when(
      () => getNeighbourChapterUseCase.execute(
        chapterId: any(named: 'chapterId'),
        count: any(named: 'count'),
        direction: any(named: 'direction'),
      ),
    ).thenAnswer((_) async => const []);

    final cubit = MangaReaderScreenCubit(
      initialState: MangaReaderScreenState(
        source: MangaDexSourceExternal(),
        chapterId: 'c-1',
        mangaId: 'm-1',
      ),
      getChapterUseCase: getChapterUseCase,
      updateChapterUseCase: MockUpdateChapterUseCase(),
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
      recrawlUseCase: recrawlUseCase,
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      getNeighbourChapterUseCase: getNeighbourChapterUseCase,
      listenPrefetchChapterConfig: mockListenPrefetchChapterConfig(),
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

    verifyZeroInteractions(getChapterUseCase);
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
      logBox: mockLogBox(),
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
    late MockLogBox logBox;
    late MangaReaderScreenCubit cubit;

    setUp(() {
      getChapterUseCase = MockGetChapterUseCase();
      updateChapterUseCase = MockUpdateChapterUseCase();
      getNeighbourChapterUseCase = MockGetNeighbourChapterUseCase();
      logBox = mockLogBox();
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
        logBox: logBox,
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

    test('a failed neighbour lookup keeps the pages (#215, #368)', () async {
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

      // The prefetch uses the same lookup, so both of them log (#268).
      await cubit.init(useCache: true);

      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.isLoadingNeighbourChapters, isFalse);
      expect(cubit.state.chapter?.id, 'c-1');
      expect(cubit.state.error, isNull);
      expect(logBox.storage.liveStorage.data, hasLength(2));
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
      cubit.onPageShown();
      await expectLater(cubit.close(), throwsA(anything));
      expect(cubit.isClosed, isTrue);
    });
  });

  group('reload (#268)', () {
    late MockGetChapterUseCase getChapterUseCase;
    late MockGetNeighbourChapterUseCase getNeighbourChapterUseCase;
    late MockLogBox logBox;
    late MangaReaderScreenCubit cubit;

    setUp(() {
      getChapterUseCase = MockGetChapterUseCase();
      getNeighbourChapterUseCase = MockGetNeighbourChapterUseCase();
      logBox = mockLogBox();
      final updateChapterUseCase = MockUpdateChapterUseCase();
      when(
        () => updateChapterUseCase.updateLastRead(
          chapterId: any(named: 'chapterId'),
        ),
      ).thenAnswer((_) async {});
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
        logBox: logBox,
      );
      addTearDown(cubit.close);
    });

    /// Hands out one completer per chapter load, in call order.
    List<Completer<Result<Chapter>>> stubChapters() {
      final loads = <Completer<Result<Chapter>>>[];
      when(
        () => getChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) {
        final load = Completer<Result<Chapter>>();
        loads.add(load);
        return load.future;
      });
      return loads;
    }

    /// Answers the neighbour lookup of the screen (count 1) with [screen] and
    /// the lookup of the prefetch (count 0 here) with [prefetch].
    void stubNeighbours({
      required Future<List<Chapter>> Function(NextChapterDirection) screen,
      Future<List<Chapter>> Function()? prefetch,
    }) {
      when(
        () => getNeighbourChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          count: any(named: 'count'),
          direction: any(named: 'direction'),
        ),
      ).thenAnswer((invocation) {
        if (invocation.namedArguments[#count] == 0) {
          return prefetch?.call() ?? Future.value(const <Chapter>[]);
        }
        return screen(
          invocation.namedArguments[#direction] as NextChapterDirection,
        );
      });
    }

    final lateAnswers = <String, void Function(Completer<Object>)>{
      'data': (load) => load.complete(
        load is Completer<Result<Chapter>>
            ? Success(const Chapter(id: 'first'))
            : const <Chapter>[Chapter(id: 'first')],
      ),
      'an error': (load) => load.completeError(Exception('first failed')),
    };

    for (final MapEntry(key: name, value: answer) in lateAnswers.entries) {
      test('a late first reader load changes nothing: $name', () async {
        final loads = stubChapters();
        final firstNeighbour = Completer<List<Chapter>>();
        var lookups = 0;
        stubNeighbours(
          screen: (direction) async {
            lookups++;
            if (lookups == 1) return firstNeighbour.future;
            return [Chapter(id: 'second-${direction.name}')];
          },
        );

        final first = cubit.init();
        final second = cubit.init(useCache: false);
        loads[1].complete(Success(const Chapter(id: 'second')));
        await second;
        final settled = cubit.state;
        expect(settled.chapter?.id, 'second');
        expect(settled.error, isNull);
        expect(settled.nextChapterId, 'second-next');
        expect(settled.previousChapterId, 'second-previous');
        expect(settled.isLoading, isFalse);
        expect(settled.isLoadingNeighbourChapters, isFalse);

        answer(loads[0]);
        answer(firstNeighbour);
        await first;

        expect(cubit.state, settled);
      });
    }

    test('a late first reader load keeps the flags of the second', () async {
      final loads = stubChapters();
      final neighbours = [
        Completer<List<Chapter>>(),
        Completer<List<Chapter>>(),
      ];
      var lookups = 0;
      stubNeighbours(
        screen: (_) async {
          lookups++;
          return lookups <= 2 ? neighbours[lookups - 1].future : const [];
        },
      );

      final first = cubit.init();
      final second = cubit.init(useCache: false);
      loads[0].complete(Success(const Chapter(id: 'first')));
      neighbours[0].complete(const [Chapter(id: 'first')]);
      await first;

      expect(cubit.state.isLoading, isTrue);
      expect(cubit.state.isLoadingNeighbourChapters, isTrue);
      expect(cubit.state.chapter, isNull);
      expect(cubit.state.nextChapterId, isNull);

      loads[1].complete(Success(const Chapter(id: 'second')));
      neighbours[1].complete(const [Chapter(id: 'second-next')]);
      await second;
      expect(cubit.state.isLoading, isFalse);
      expect(cubit.state.isLoadingNeighbourChapters, isFalse);
    });

    test('a failed neighbour prefetch keeps the chapter', () async {
      final loads = stubChapters();
      stubNeighbours(
        screen: (direction) async => [Chapter(id: direction.name)],
        prefetch: () async => throw Exception('prefetch failed'),
      );

      final init = cubit.init();
      loads[0].complete(Success(const Chapter(id: 'c-1')));
      await init;

      expect(cubit.state.chapter?.id, 'c-1');
      expect(cubit.state.error, isNull);
      expect(cubit.state.nextChapterId, 'next');
      expect(logBox.storage.liveStorage.data, hasLength(1));
    });
  });

  group('mark as read (#324)', () {
    late MockGetChapterUseCase getChapterUseCase;
    late MockUpdateChapterUseCase updateChapterUseCase;
    late MangaReaderScreenCubit cubit;

    setUp(() {
      getChapterUseCase = MockGetChapterUseCase();
      updateChapterUseCase = MockUpdateChapterUseCase();
      when(
        () => updateChapterUseCase.updateLastRead(
          chapterId: any(named: 'chapterId'),
        ),
      ).thenAnswer((_) async {});
      final getNeighbourChapterUseCase = MockGetNeighbourChapterUseCase();
      when(
        () => getNeighbourChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          count: any(named: 'count'),
          direction: any(named: 'direction'),
        ),
      ).thenAnswer((_) async => const <Chapter>[]);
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
        logBox: mockLogBox(),
      );
    });

    void stubChapter(Future<Result<Chapter>> Function() answer) {
      when(
        () => getChapterUseCase.execute(
          chapterId: any(named: 'chapterId'),
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) => answer());
    }

    const chapter = Chapter(id: 'c-1', images: ['https://host/1.png']);

    void verifyNotMarked() {
      verifyNever(
        () => updateChapterUseCase.updateLastRead(
          chapterId: any(named: 'chapterId'),
        ),
      );
    }

    test('a shown page marks the chapter as read once', () async {
      stubChapter(() async => Success(chapter));
      await cubit.init();

      cubit.onPageShown();
      cubit.onPageShown();
      await cubit.close();

      verify(
        () => updateChapterUseCase.updateLastRead(chapterId: 'c-1'),
      ).called(1);
    });

    test('a reload that fails after a shown page keeps the mark', () async {
      stubChapter(() async => Success(chapter));
      await cubit.init();
      cubit.onPageShown();

      stubChapter(() async => Error(Exception('reload failed')));
      await cubit.init(useCache: false);
      expect(cubit.state.error, isNotNull);
      await cubit.close();

      verify(
        () => updateChapterUseCase.updateLastRead(chapterId: 'c-1'),
      ).called(1);
    });

    test('a failed load does not mark the chapter', () async {
      stubChapter(() async => Error(Exception('load failed')));
      await cubit.init();

      await cubit.close();

      verifyNotMarked();
    });

    test('an empty page list does not mark the chapter', () async {
      stubChapter(() async => Success(const Chapter(id: 'c-1', images: [])));
      await cubit.init();

      await cubit.close();

      verifyNotMarked();
    });

    test('pages that were never shown do not mark the chapter', () async {
      stubChapter(() async => Success(chapter));
      await cubit.init();

      await cubit.close();

      verifyNotMarked();
    });

    test('a close before the load ends does not mark the chapter', () async {
      final load = Completer<Result<Chapter>>();
      stubChapter(() => load.future);
      final init = cubit.init();

      await cubit.close();
      load.complete(Success(chapter));
      await init;

      verifyNotMarked();
    });

    test('onPageShown emits no state', () async {
      final states = <MangaReaderScreenState>[];
      final subscription = cubit.stream.listen(states.add);
      addTearDown(subscription.cancel);

      cubit.onPageShown();
      await pumpEventQueue();

      expect(states, isEmpty);
      await cubit.close();
    });
  });
}
