// Widget tests for MangaDetailScreen's download entry points (issue #119):
// the download popup menu, the manga long-press menu and the per-chapter
// long-press must all reach the prefetch pipeline — no "under construction"
// banner and no silent no-op. Cubit behavior is covered in
// manga_detail_screen_cubit_test.dart; this file verifies the screen wiring
// (which menu item reaches which cubit method, and which snackbar appears).
// Also covers the origin that the share sheet needs on an iPad (issue #268), and
// that sharing does not lock the app (issue #301), a tap on a genre
// (issue #325), Prefetch in the manga long-press menu (issue #328), a long
// error in the header (issue #371), and large text (issue #393).
//
// Run with: fvm flutter test test/src/manga_detail_screen/manga_detail_screen_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart' hide Storage;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen.dart';
import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen_cubit.dart';
import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen_state.dart';
import 'package:ui_common/ui_common.dart';

import '../../mock/mock.dart';

class _NullCacheManager extends Mock implements ImagesCacheManager {}

class _MockLogBox extends Mock implements LogBox {}

/// Records what the screen shares instead of opening the system sheet.
class _FakeSharePlatform extends SharePlatform {
  _FakeSharePlatform({required this.runOwnWindowUseCase});

  final _FakeRunOwnWindowUseCase runOwnWindowUseCase;

  ShareParams? params;
  final calledInOwnWindow = <bool>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    calledInOwnWindow.add(runOwnWindowUseCase.isOpen);
    return const ShareResult('', ShareResultStatus.success);
  }
}

/// Knows whether a call runs inside an own window (#301).
class _FakeRunOwnWindowUseCase implements RunOwnWindowUseCase {
  bool isOpen = false;

  @override
  Future<T> runOwnWindow<T>(Future<T> Function() open) async {
    isOpen = true;
    try {
      return await open();
    } finally {
      isOpen = false;
    }
  }
}

/// Tall enough that the app bar (expandedHeight = 40% of the viewport height)
/// still leaves the chapter list's action row inside the visible area; the
/// download menu button is otherwise below the fold and cannot be hit-tested.
const Size _viewport = Size(800, 2000);

/// Pumps [frames] of 200ms each. pumpAndSettle times out while something on
/// the screen loads (see CLAUDE.md known blockers).
Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  late MockGetAllChapterUseCase getAllChapterUseCase;
  late MockPrefetchMangaUseCase prefetchMangaUseCase;
  late MockPrefetchChapterUseCase prefetchChapterUseCase;
  late MockDownloadUseCase downloadUseCase;
  late _NullCacheManager imagesCacheManager;
  late _MockLogBox logBox;
  late _FakeRunOwnWindowUseCase runOwnWindowUseCase;
  late MangaDetailScreenCubit cubit;

  const manga = Manga(id: 'm-1', source: 'Manga Dex', title: 'Solo Leveling');
  const similarManga = Manga(
    id: 's-1',
    source: 'Manga Dex',
    title: 'Similar Manga',
  );
  const chapters = [
    Chapter(id: 'a', chapter: '1'),
    Chapter(id: 'b', chapter: '2'),
  ];

  setUpAll(() {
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

  setUp(() {
    getAllChapterUseCase = MockGetAllChapterUseCase();
    prefetchMangaUseCase = MockPrefetchMangaUseCase();
    prefetchChapterUseCase = MockPrefetchChapterUseCase();
    downloadUseCase = mockDownloadUseCase();
    imagesCacheManager = _NullCacheManager();
    logBox = _MockLogBox();
    runOwnWindowUseCase = _FakeRunOwnWindowUseCase();
    // LogBox.log is an extension method, so mocktail cannot intercept it: the
    // real body runs and calls storage.add. The download handler's catch logs,
    // so without a real Storage behind the field that log would throw from
    // inside the code under test and the snackbar would never appear.
    when(
      () => logBox.storage,
    ).thenReturn(Storage(liveDataStorage: MemoryStorage()));

    // CachedNetworkImage reaches the cache manager before the network. A bare
    // mock would throw MissingStubError from inside the image loader; failing
    // the fetch instead lets the widgets fall back to their errorWidget.
    when(
      () => imagesCacheManager.getSingleFile(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
      ),
    ).thenAnswer((_) => Future.error(Exception('no cache in widget tests')));

    when(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: any(named: 'mangaId'),
        parameter: any(named: 'parameter'),
      ),
    ).thenAnswer((_) async => chapters);
  });

  MangaDetailScreenCubit buildCubit({
    MangaDetailScreenState? initialState,
    MockGetMangaUseCase? getMangaUseCase,
    MockSearchChapterUseCase? searchChapterUseCase,
    MockSearchMangaUseCase? searchMangaUseCase,
    MockAddToLibraryUseCase? addToLibraryUseCase,
  }) {
    final listenDownloadedChapterUseCase = MockListenDownloadedChapterUseCase();
    when(
      () => listenDownloadedChapterUseCase.execute(
        mangaId: any(named: 'mangaId'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    final result = MangaDetailScreenCubit(
      initialState:
          initialState ??
          MangaDetailScreenState(
            // The identity MangaDetailScreen.create puts in from the route
            // params — download() resolves its target from mangaId + source,
            // not from the loaded record (review on #119).
            mangaId: 'm-1',
            manga: manga,
            source: MangaDexSourceExternal(),
            chapters: chapters,
            totalChapter: 2,
            similarManga: [similarManga],
          ),
      getMangaUseCase: getMangaUseCase ?? MockGetMangaUseCase(),
      searchMangaUseCase: searchMangaUseCase ?? MockSearchMangaUseCase(),
      searchChapterUseCase: searchChapterUseCase ?? MockSearchChapterUseCase(),
      addToLibraryUseCase: addToLibraryUseCase ?? MockAddToLibraryUseCase(),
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
    // The constructor registers four stream subscriptions plus, when the state
    // carries a mangaId, the downloaded-chapter listener; close() cancels
    // them, so an unclosed cubit leaks every one.
    addTearDown(result.close);
    return result;
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    MangaMenu? onMangaMenu,
    ValueSetter<Tag>? onTapTag,
    Size viewport = _viewport,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: MangaDetailScreen(
            imagesCacheManager: imagesCacheManager,
            logBox: logBox,
            runOwnWindowUseCase: runOwnWindowUseCase,
            onMangaMenu: (manga, isOnLibrary) async => onMangaMenu,
            onTapTag: onTapTag,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  /// Opens the download popup menu and picks [option] ('Unread' or 'All').
  Future<void> tapDownloadOption(WidgetTester tester, String option) async {
    await tester.tap(find.byIcon(Icons.download));
    await pumpFrames(tester);
    await tester.tap(find.text(option));
    await pumpFrames(tester);
  }

  /// Chapter ids passed to downloadChapter, in call order.
  List<String?> enqueuedChapterIds() {
    final verification = verify(
      () => downloadUseCase.downloadChapter(
        mangaId: any(named: 'mangaId'),
        source: any(named: 'source'),
        chapterId: captureAny(named: 'chapterId'),
      ),
    );
    verification.called(greaterThan(0));
    return verification.captured.cast<String?>();
  }

  /// Manga ids the chapter-list fetch was asked for, in call order. The stub
  /// answers every id identically, so this is the only thing that separates
  /// "downloaded the long-pressed manga" from "downloaded the one on screen".
  List<String> fetchedMangaIds() {
    final verification = verify(
      () => getAllChapterUseCase.execute(
        source: any(named: 'source'),
        mangaId: captureAny(named: 'mangaId'),
        parameter: any(named: 'parameter'),
      ),
    );
    verification.called(greaterThan(0));
    return verification.captured.cast<String>();
  }

  testWidgets('a failed add shows a message and keeps the heart (#286)', (
    tester,
  ) async {
    registerFallbackValue(const Manga());
    final addToLibraryUseCase = MockAddToLibraryUseCase();
    when(
      () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
    ).thenAnswer((_) async => Error<bool>(Exception('write failed')));
    cubit = buildCubit(addToLibraryUseCase: addToLibraryUseCase);
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.favorite_outline));
    await pumpFrames(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Could not add to library'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_outline), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsNothing);
  });

  testWidgets('the same failure twice shows two messages (#286)', (
    tester,
  ) async {
    registerFallbackValue(const Manga());
    // One object, so both failures are equal: only the clear between the two
    // changes lets the second one reach the listener.
    final error = Exception('write failed');
    final addToLibraryUseCase = MockAddToLibraryUseCase();
    when(
      () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
    ).thenAnswer((_) async => Error<bool>(error));
    cubit = buildCubit(addToLibraryUseCase: addToLibraryUseCase);
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.favorite_outline));
    await pumpFrames(tester);
    expect(find.text('Could not add to library'), findsOneWidget);

    // Past the snackbar's display time, then its exit animation.
    await tester.pump(const Duration(seconds: 5));
    await pumpFrames(tester);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.byIcon(Icons.favorite_outline));
    await pumpFrames(tester);
    expect(find.text('Could not add to library'), findsOneWidget);
  });

  group('the Downloaded filter needs no connection (#329)', () {
    const downloaded = [
      Chapter(id: 'c-1', chapter: '1'),
      Chapter(id: 'c-2', chapter: '2'),
    ];

    MangaDetailScreenState offline({
      required bool isFiltered,
      List<Chapter>? downloadedChapters = downloaded,
      Exception? error,
      bool isLoading = false,
    }) {
      return MangaDetailScreenState(
        mangaId: 'm-1',
        manga: manga,
        source: MangaDexSourceExternal(),
        config: ChapterConfig(downloaded: isFiltered, unread: false),
        downloadedChapters: downloadedChapters,
        errorChapters: error,
        isLoadingChapters: isLoading,
        isLoadingManga: isLoading,
        totalChapter: 40,
        hasNextPageChapter: true,
      );
    }

    testWidgets('a source that fails does not hide the chapters', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: offline(isFiltered: true, error: Exception('no network')),
      );
      await pumpScreen(tester);

      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.text('Chapter 2'), findsOneWidget);
      expect(find.text('2 Chapters'), findsOneWidget);
      expect(find.textContaining('no network'), findsNothing);
      // No next page of the source: the list is complete.
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('without the filter the error shows', (tester) async {
      cubit = buildCubit(
        initialState: offline(
          isFiltered: false,
          error: Exception('no network'),
        ),
      );
      await pumpScreen(tester);

      expect(find.textContaining('no network'), findsOneWidget);
      expect(find.text('Chapter 1'), findsNothing);
    });

    testWidgets('a source that does not answer does not hide the chapters', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: offline(isFiltered: true, isLoading: true),
      );
      await pumpScreen(tester);

      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.text('2 Chapters'), findsOneWidget);
    });

    testWidgets('chapters that are not loaded do not look empty', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: offline(isFiltered: true, downloadedChapters: null),
      );
      await pumpScreen(tester);

      expect(find.text('No Chapter'), findsNothing);
      expect(find.byType(ShimmerLoading), findsWidgets);
    });
  });

  group('stored chapters without a connection (#385)', () {
    late MockSearchChapterUseCase searchChapterUseCase;

    MangaDetailScreenState offline({
      bool showsStoredChapters = true,
      bool isFiltered = false,
      String webUrl = 'https://mangadex.org/title/m-1',
    }) {
      return MangaDetailScreenState(
        mangaId: 'm-1',
        manga: manga.copyWith(webUrl: webUrl),
        source: MangaDexSourceExternal(),
        config: ChapterConfig(downloaded: isFiltered, unread: false),
        chapters: chapters,
        totalChapter: 2,
        downloadedChapters: const [Chapter(id: 'c-1', chapter: '1')],
        errorChapters: Exception('no network'),
        showsStoredChapters: showsStoredChapters,
      );
    }

    setUp(() {
      searchChapterUseCase = MockSearchChapterUseCase();
      when(
        () => searchChapterUseCase.execute(
          parameter: any(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async {
        return Success(
          Pagination(data: chapters, total: 2, hasNextPage: false),
        );
      });
    });

    testWidgets('the chapters show under a banner that asks again', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: offline(),
        searchChapterUseCase: searchChapterUseCase,
      );
      await pumpScreen(tester);

      // Inside the list: see the banner of a moved source (#206).
      final banner = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(StoredChaptersBannerWidget),
      );
      expect(banner, findsOneWidget);
      expect(find.text('2 Chapters'), findsOneWidget);
      expect(find.text('Chapter 1'), findsOneWidget);

      await tester.tap(
        find.descendant(of: banner, matching: find.text('Retry')),
      );
      await pumpFrames(tester);

      expect(find.byType(StoredChaptersBannerWidget), findsNothing);
      expect(find.textContaining('no network'), findsNothing);
      expect(find.text('Chapter 1'), findsOneWidget);
    });

    testWidgets('the error at the end of the list asks again too', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: offline(),
        searchChapterUseCase: searchChapterUseCase,
      );
      await pumpScreen(tester);

      final retry = find.descendant(
        of: find.byType(ErrorActionsWidget),
        matching: find.text('Retry'),
      );
      await tester.ensureVisible(retry);
      await pumpFrames(tester);
      await tester.tap(retry);
      await pumpFrames(tester);

      expect(find.byType(StoredChaptersBannerWidget), findsNothing);
      expect(find.byType(ErrorActionsWidget), findsNothing);
    });

    for (final (name, state) in [
      ('another error', offline(showsStoredChapters: false)),
      ('the Downloaded filter', offline(isFiltered: true)),
    ]) {
      testWidgets('$name shows no banner', (tester) async {
        cubit = buildCubit(initialState: state);
        await pumpScreen(tester);

        expect(find.byType(StoredChaptersBannerWidget), findsNothing);
        expect(find.text('Chapter 1'), findsOneWidget);
      });
    }
  });

  group('download menu (#119)', () {
    // Spec §4: "Chapter-list fetch fails -> abort + snackbar, enqueue
    // nothing". download() has no catch, so without a handler here the error
    // escapes through the void async caller and the user sees nothing at all.
    testWidgets(
      'a failed chapter-list fetch reports itself and queues nothing',
      (tester) async {
        when(
          () => getAllChapterUseCase.execute(
            source: any(named: 'source'),
            mangaId: any(named: 'mangaId'),
            parameter: any(named: 'parameter'),
          ),
        ).thenThrow(Exception('chapter fetch failed'));
        cubit = buildCubit();
        await pumpScreen(tester);

        await tapDownloadOption(tester, 'All');

        verifyNever(
          () => downloadUseCase.downloadChapter(
            mangaId: any(named: 'mangaId'),
            source: any(named: 'source'),
            chapterId: any(named: 'chapterId'),
          ),
        );
        // The handler also wraps the enqueue calls, so the message names the
        // action rather than the fetch step it most often fails at.
        // "Exception: " is stripped so the snackbar reads like the sibling
        // "Failed to add manga: ..." wording in library_manga_screen.
        expect(
          find.text('Failed to download: chapter fetch failed'),
          findsOneWidget,
        );
        // download()'s finally block resets the flag on the throw, so a
        // failed fetch must not leave the run stuck.
        expect(cubit.state.isPrefetchingAll, isFalse);
      },
    );

    testWidgets(
      'All enqueues every chapter and drops the construction banner',
      (tester) async {
        cubit = buildCubit();
        await pumpScreen(tester);

        await tapDownloadOption(tester, 'All');

        expect(enqueuedChapterIds(), ['a', 'b']);
        expect(find.textContaining('Under Construction'), findsNothing);
      },
    );

    // Routing, not just queueing: "Unread" must skip the chapters the user
    // already read, or the option is indistinguishable from "All".
    testWidgets('Unread skips the chapters with a read history', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: manga,
          source: MangaDexSourceExternal(),
          chapters: chapters,
          totalChapter: 2,
          histories: const {'a': Chapter(id: 'a', lastReadAt: null)},
        ),
      );
      await pumpScreen(tester);

      await tapDownloadOption(tester, 'Unread');

      expect(enqueuedChapterIds(), ['b']);
    });

    testWidgets('an empty target explains itself instead of doing nothing', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: manga,
          source: MangaDexSourceExternal(),
          chapters: chapters,
          totalChapter: 2,
          downloadingChapterIds: const {'a', 'b'},
        ),
      );
      await pumpScreen(tester);

      await tapDownloadOption(tester, 'All');

      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
      expect(find.text('Nothing to download'), findsOneWidget);
    });

    // download() returns 0 both for "nothing left to queue" and for "a run is
    // already in flight", and the popup stays enabled during a run — so the
    // handler has to distinguish them. Claiming "Nothing to download" mid-run
    // would be false; saying nothing at all leaves a live control that appears
    // broken. It reports the run instead (#119). The message names no action,
    // since isPrefetchingAll is also set by the app bar's prefetch-all run.
    testWidgets('a run already in flight says so instead of nothing to do', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: manga,
          source: MangaDexSourceExternal(),
          chapters: chapters,
          totalChapter: 2,
          isPrefetchingAll: true,
        ),
      );
      await pumpScreen(tester);

      await tapDownloadOption(tester, 'All');

      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
      expect(find.text('A bulk download is already running'), findsOneWidget);
      expect(find.text('Nothing to download'), findsNothing);
    });
  });

  group('manga long-press menu (#119)', () {
    Future<void> longPressSimilarManga(WidgetTester tester) async {
      await tester.tap(find.text('Similar'));
      await pumpFrames(tester);
      await tester.longPress(find.text('Similar Manga'));
      await pumpFrames(tester);
    }

    testWidgets('Download enqueues every chapter of the long-pressed manga', (
      tester,
    ) async {
      cubit = buildCubit();
      await pumpScreen(tester, onMangaMenu: MangaMenu.download);

      await longPressSimilarManga(tester);

      expect(enqueuedChapterIds(), ['a', 'b']);
      // The routing assertion that matters: the getAllChapterUseCase stub
      // answers every mangaId with the same chapters, so the enqueued ids
      // above are identical whether the menu targeted the long-pressed manga
      // or the one on screen. Only the requested id tells them apart.
      expect(fetchedMangaIds(), ['s-1']);
      expect(find.textContaining('Under Construction'), findsNothing);
      // The similar manga's chapters are NOT staged into the screen's set —
      // it renders this manga's chapter rows' spinners.
      expect(cubit.state.prefetchedChapterIds, isEmpty);
    });

    // The menu routes through the same handler as the header popup, so it
    // gets the same empty-target feedback instead of silently doing nothing.
    testWidgets('Download explains an empty target', (tester) async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: manga,
          source: MangaDexSourceExternal(),
          downloadingChapterIds: const {'a', 'b'},
          similarManga: const [similarManga],
        ),
      );
      await pumpScreen(tester, onMangaMenu: MangaMenu.download);

      await longPressSimilarManga(tester);

      verifyNever(
        () => downloadUseCase.downloadChapter(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          chapterId: any(named: 'chapterId'),
        ),
      );
      expect(find.text('Nothing to download'), findsOneWidget);
    });

    // The menu used to prefetch the manga on screen (#328).
    testWidgets('Prefetch queues the long-pressed manga', (tester) async {
      cubit = buildCubit();
      await pumpScreen(tester, onMangaMenu: MangaMenu.prefetch);

      await longPressSimilarManga(tester);

      verify(
        () => prefetchMangaUseCase.prefetchManga(
          mangaId: 's-1',
          source: any(named: 'source'),
        ),
      ).called(1);
      verify(
        () => prefetchChapterUseCase.prefetchChapters(
          mangaId: 's-1',
          source: any(named: 'source'),
        ),
      ).called(1);
      verifyNever(
        () => getAllChapterUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          parameter: any(named: 'parameter'),
        ),
      );
      final tile = tester.widget<MangaItemWidget>(find.byType(MangaItemWidget));
      expect(tile.isPrefetching, isTrue);
    });
  });

  group('chapter long-press (#119)', () {
    testWidgets('enqueues that chapter only', (tester) async {
      cubit = buildCubit();
      await pumpScreen(tester);

      await tester.longPress(find.text('Chapter 2'));
      await pumpFrames(tester);

      expect(enqueuedChapterIds(), ['b']);
    });

    // The tile already renders a progress spinner for a queued chapter, so a
    // repeat long-press has visible feedback — but it must not enqueue twice.
    testWidgets('a queued chapter is not enqueued twice', (tester) async {
      cubit = buildCubit();
      await pumpScreen(tester);

      await tester.longPress(find.text('Chapter 2'));
      await pumpFrames(tester);
      await tester.longPress(find.text('Chapter 2'));
      await pumpFrames(tester);

      expect(enqueuedChapterIds(), ['b']);
    });
  });

  // Issue #131: artist credits display alongside author in the subtitle.
  testWidgets('the subtitle shows the artist when present (#131)', (
    tester,
  ) async {
    cubit = buildCubit(
      initialState: MangaDetailScreenState(
        mangaId: 'm-1',
        manga: manga.copyWith(
          author: 'Author One',
          artist: 'Artist One',
          status: 'ongoing',
        ),
        source: MangaDexSourceExternal(),
        chapters: chapters,
        totalChapter: 2,
      ),
    );
    await pumpScreen(tester);

    expect(find.textContaining('Artist One'), findsOneWidget);
  });

  // Issue #206: a manga whose source moved to another domain is frozen — the
  // chapter tab shows the moved-source banner above the chapter list; a
  // current-host manga shows none.
  group('moved source mark (#206)', () {
    testWidgets('a moved manga shows the banner on the chapter tab', (
      tester,
    ) async {
      final fake = FakeScrapedSourceExternal(name: 'Scraped Example');
      bindSources([fake]);
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(
            id: 'm-1',
            source: 'Scraped Example',
            title: 'Solo Leveling',
            webUrl: 'https://old.example/t',
          ),
          source: fake,
          chapters: chapters,
          totalChapter: 2,
        ),
      );
      await pumpScreen(tester);

      expect(
        find.text(
          'Source moved — Scraped Example no longer serves old.example. '
          "Showing your saved copy; this manga can't be updated.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('the banner scrolls inside the chapter list', (tester) async {
      final fake = FakeScrapedSourceExternal(name: 'Scraped Example');
      bindSources([fake]);
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(
            id: 'm-1',
            source: 'Scraped Example',
            title: 'Solo Leveling',
            webUrl: 'https://old.example/t',
          ),
          source: fake,
          chapters: chapters,
          totalChapter: 2,
        ),
      );
      await pumpScreen(tester);

      // Regression (#206): the chapter tab is the top of a NestedScrollView
      // body, so a banner placed outside the chapter list's scroll view is
      // painted behind the collapsing app bar and never seen. It must be the
      // ListWidget header, i.e. a child of the chapter list's CustomScrollView.
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(SourceMovedBannerWidget),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a manga on a current host shows no banner', (tester) async {
      final fake = FakeScrapedSourceExternal(name: 'Scraped Example');
      bindSources([fake]);
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: const Manga(
            id: 'm-1',
            source: 'Scraped Example',
            title: 'Solo Leveling',
            webUrl: 'https://scraped.example.com/t',
          ),
          source: fake,
          chapters: chapters,
          totalChapter: 2,
        ),
      );
      await pumpScreen(tester);

      expect(find.textContaining('Source moved'), findsNothing);
    });
  });

  group('app bar states (#216)', () {
    late MockGetMangaUseCase getMangaUseCase;
    late MockSearchChapterUseCase searchChapterUseCase;
    late MockSearchMangaUseCase searchMangaUseCase;

    setUp(() {
      getMangaUseCase = MockGetMangaUseCase();
      when(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer(
        (_) async => Success(
          const Manga(id: 'm-1', source: 'Manga Dex', title: 'Solo Leveling'),
        ),
      );
      // Reload runs init(useCache: false), whose initChapter/
      // initSimilarManga(refresh: true) clear both caches.
      searchChapterUseCase = MockSearchChapterUseCase();
      when(
        () => searchChapterUseCase.clear(
          parameter: any(named: 'parameter'),
        ),
      ).thenAnswer((_) async {});
      searchMangaUseCase = MockSearchMangaUseCase();
      when(
        () => searchMangaUseCase.clear(parameter: any(named: 'parameter')),
      ).thenAnswer((_) async {});
    });

    testWidgets('a failed load shows the error and Reload, never a spinner', (
      tester,
    ) async {
      cubit = buildCubit(
        getMangaUseCase: getMangaUseCase,
        searchChapterUseCase: searchChapterUseCase,
        searchMangaUseCase: searchMangaUseCase,
        initialState: MangaDetailScreenState(
          source: MangaDexSourceExternal(),
          mangaId: 'm-1',
          errorManga: Exception('fetch failed'),
          isLoadingManga: false,
          chapters: const [],
          similarManga: const [],
        ),
      );
      await pumpScreen(tester);

      // The old app bar spun whenever coverUrl was null, regardless of
      // isLoadingManga/errorManga — a failed load spun forever.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('fetch failed'), findsOneWidget);
      expect(find.text('Reload'), findsOneWidget);

      await tester.tap(find.text('Reload'));
      await pumpFrames(tester);

      // Reload re-runs the whole init bypassing the cache (#216 design).
      verify(
        () => getMangaUseCase.execute(
          mangaId: any(named: 'mangaId'),
          source: any(named: 'source'),
          useCache: false,
        ),
      ).called(1);
    });

    group('a long error (#371)', () {
      final error = Exception(List.filled(60, 'no connection').join(' '));

      Future<void> pumpError(
        WidgetTester tester, {
        required Size viewport,
        double textScale = 1,
      }) async {
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        cubit = buildCubit(
          getMangaUseCase: getMangaUseCase,
          searchChapterUseCase: searchChapterUseCase,
          searchMangaUseCase: searchMangaUseCase,
          initialState: MangaDetailScreenState(
            source: MangaDexSourceExternal(),
            mangaId: 'm-1',
            errorManga: error,
            isLoadingManga: false,
            // The row with the chapter count is too wide in the test font.
            isLoadingChapters: true,
            chapters: const [],
            similarManga: const [],
          ),
        );
        await pumpScreen(tester, viewport: viewport);
      }

      for (final viewport in [const Size(800, 360), const Size(390, 844)]) {
        for (final textScale in [1.0, 2.0, 3.12]) {
          testWidgets('keeps Reload in reach: $viewport x$textScale', (
            tester,
          ) async {
            await pumpError(tester, viewport: viewport, textScale: textScale);
            expect(tester.takeException(), isNull);

            final header = tester.getRect(find.byType(FlexibleAppBarBuilder));
            final button = tester.getRect(find.text('Reload'));
            expect(button.bottom, lessThanOrEqualTo(header.bottom - 46));

            await tester.tap(find.text('Reload'));
            await tester.idle();
            verify(
              () => getMangaUseCase.execute(
                mangaId: any(named: 'mangaId'),
                source: any(named: 'source'),
                useCache: false,
              ),
            ).called(1);
          });
        }
      }

      testWidgets('goes away with the header', (tester) async {
        await pumpError(tester, viewport: const Size(390, 844), textScale: 3.12);

        await tester.drag(find.byType(NestedScrollView), const Offset(0, -600));
        await pumpFrames(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Reload'), findsNothing);
      });
    });

    testWidgets('loaded without a cover shows the placeholder only (#216)', (
      tester,
    ) async {
      cubit = buildCubit();
      await pumpScreen(tester);

      expect(find.byIcon(Icons.broken_image_outlined), findsWidgets);
      expect(find.text('Reload'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('loading without a cover keeps the spinner (#216)', (
      tester,
    ) async {
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          source: MangaDexSourceExternal(),
          mangaId: 'm-1',
          isLoadingManga: true,
          chapters: const [],
          similarManga: const [],
        ),
      );
      await pumpScreen(tester);

      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.text('Reload'), findsNothing);
    });
  });

  group('large text and a long title (#393)', () {
    for (final viewport in const [
      Size(393, 852),
      Size(852, 393),
      Size(320, 568),
    ]) {
      for (final textScale in const [1.0, 2.0, 3.12]) {
        testWidgets('everything is in reach: $viewport x$textScale', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          cubit = buildCubit(
            initialState: MangaDetailScreenState(
              mangaId: 'm-1',
              manga: Manga(
                id: 'm-1',
                source: 'Manga Dex',
                author: 'An Author',
                title: List.filled(20, 'long title').join(' '),
                webUrl: 'https://mangadex.org/title/m-1',
              ),
              source: MangaDexSourceExternal(),
              chapters: chapters,
              totalChapter: 200,
              similarManga: const [],
            ),
          );
          await pumpScreen(tester, viewport: viewport);
          expect(tester.takeException(), isNull);

          // The title box is above the buttons in the stack.
          void expectButtons() {
            expect(find.byType(BackButton).hitTestable(), findsOneWidget);
            for (final icon in [
              Icons.favorite_outline,
              Icons.web,
              Icons.share,
            ]) {
              expect(find.byIcon(icon).hitTestable(), findsOneWidget);
            }
          }

          expectButtons();
          expect(find.byIcon(Icons.filter_list).hitTestable(), findsOneWidget);

          for (final name in [
            'Chapter',
            'Description',
            'Similar',
            '200 Chapters',
          ]) {
            final text = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.text(name),
                matching: find.byType(RichText),
              ),
            );
            final reason = '"$name" is cut';
            expect(
              text.size.width,
              greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity)),
              reason: reason,
            );
            expect(
              text.size.height,
              greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
              reason: reason,
            );
          }
          // A tab is a third of the window, and 46 high.
          final shown = tester.getRect(find.text('Description'));
          expect(shown.width, lessThanOrEqualTo(viewport.width / 3));
          expect(shown.height, lessThanOrEqualTo(46));

          // The title moves between the buttons while the header gets smaller.
          final controller = tester
              .widget<NestedScrollView>(find.byType(NestedScrollView))
              .controller!;
          for (var offset = 20.0; offset <= 400; offset += 20) {
            controller.jumpTo(offset);
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 'offset $offset');
            expectButtons();
          }
          final title = tester.getRect(find.textContaining('long title'));
          expect(title.height, lessThanOrEqualTo(kToolbarHeight));
          expectButtons();
        });
      }
    }

    testWidgets('the title grows to 1.34 times', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3.12;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      cubit = buildCubit();
      await pumpScreen(tester, viewport: const Size(393, 852));

      final context = tester.element(find.text('Solo Leveling'));
      expect(MediaQuery.textScalerOf(context).scale(10), closeTo(13.4, 0.001));
    });
  });

  testWidgets('sharing gives the button as origin (#268)', (tester) async {
    // SharePlus reads the platform once, on its first use.
    final platform = _FakeSharePlatform(
      runOwnWindowUseCase: runOwnWindowUseCase,
    );
    final original = SharePlatform.instance;
    SharePlatform.instance = platform;
    addTearDown(() => SharePlatform.instance = original);
    cubit = buildCubit(
      initialState: MangaDetailScreenState(
        mangaId: 'm-1',
        manga: manga.copyWith(webUrl: 'https://mangadex.org/title/m-1'),
        source: MangaDexSourceExternal(),
      ),
    );
    await pumpScreen(tester);

    final button = find.widgetWithIcon(IconButton, Icons.share);
    await tester.tap(button);
    await pumpFrames(tester);

    final origin = platform.params?.sharePositionOrigin;
    expect(origin, isNotNull);
    expect(origin?.isEmpty, isFalse);
    expect(origin, tester.getRect(button));
    expect(
      platform.params?.uri,
      Uri.parse('https://mangadex.org/title/m-1'),
    );
    expect(platform.calledInOwnWindow, [true]);
  });

  group('a tap on a genre (#325)', () {
    const message = 'Could not find this genre. Try again later.';

    /// Opens the description tab of a manga with the genre [tag] and taps it.
    /// Returns the genres that the screen reported.
    Future<List<Tag>> tapGenre(
      WidgetTester tester,
      Tag tag, {
      SourceExternal? source,
    }) async {
      final tapped = <Tag>[];
      cubit = buildCubit(
        initialState: MangaDetailScreenState(
          mangaId: 'm-1',
          manga: manga.copyWith(tags: [tag]),
          source: source ?? MangaDexSourceExternal(),
        ),
      );
      await pumpScreen(tester, onTapTag: tapped.add);
      await tester.tap(find.text('Description'));
      await pumpFrames(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Action'));
      await pumpFrames(tester);
      return tapped;
    }

    testWidgets('without an id shows a message', (tester) async {
      final tapped = await tapGenre(tester, const Tag(name: 'Action'));

      expect(tapped, isEmpty);
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('of a source without a genre filter says so', (tester) async {
      final tapped = await tapGenre(
        tester,
        const Tag(id: 'action', name: 'Action'),
        source: FakeScrapedSourceExternal(filters: const SourceFilters()),
      );

      expect(tapped, isEmpty);
      expect(find.text('This source cannot filter by genre.'), findsOneWidget);
      expect(find.text(message), findsNothing);
    });

    testWidgets('with an id reports the genre', (tester) async {
      const tag = Tag(id: 'action', name: 'Action');

      final tapped = await tapGenre(tester, tag);

      expect(tapped, [tag]);
      expect(find.text(message), findsNothing);
    });
  });
}
