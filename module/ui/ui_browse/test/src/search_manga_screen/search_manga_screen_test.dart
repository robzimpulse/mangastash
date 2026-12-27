// Tests for SearchMangaScreen's DefaultTabController key (issue #221):
// sources can change while the screen is mounted; without recreating the
// controller for the new list (ValueKey on the source names) the
// TabBar/TabBarView length mismatch throws during the rebuild, and a replaced
// source keeps the grid of the old one (issue #268).
//
// Run: fvm flutter test test/src/search_manga_screen/search_manga_screen_test.dart
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_browse/src/search_manga_screen/search_manga_screen.dart';
import 'package:ui_browse/src/search_manga_screen/search_manga_screen_cubit.dart';
import 'package:ui_browse/src/widget/manga_grid_widget/manga_grid_widget.dart';
import 'package:ui_browse/src/widget/manga_grid_widget/manga_grid_widget_cubit.dart';
import 'package:ui_browse/src/widget/manga_grid_widget/manga_grid_widget_state.dart';
import 'package:ui_common/ui_common.dart';

import '../../mock/mock.dart';

class _MockListenSourcesUseCase extends Mock implements ListenSourcesUseCase {}

class _NullCacheManager extends Mock implements ImagesCacheManager {}

void main() {
  late _MockListenSourcesUseCase listenSourcesUseCase;
  late BehaviorSubject<List<SourceExternal>> sourcesSubject;

  setUpAll(() {
    registerFallbackValue(
      const SourceSearchMangaParameter(
        source: '',
        parameter: SearchMangaParameter(),
      ),
    );
  });

  setUp(() {
    sourcesSubject = BehaviorSubject<List<SourceExternal>>();
    listenSourcesUseCase = _MockListenSourcesUseCase();
    when(
      () => listenSourcesUseCase.sourceStateStream,
    ).thenAnswer((_) => sourcesSubject);
  });

  tearDown(() => sourcesSubject.close());

  testWidgets('sources changing while mounted does not crash the tabs (#221)', (
    tester,
  ) async {
    final one = FakeScrapedSourceExternal();
    final two = FakeScrapedSourceExternal();
    final three = FakeScrapedSourceExternal();
    sourcesSubject.add([one, two]);

    final cubit = SearchMangaScreenCubit(
      listenSourceUseCase: listenSourcesUseCase,
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: SearchMangaScreen(
            imagesCacheManager: _NullCacheManager(),
            widgetBuilder: (source, cubit) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
    // Let the two-tab layout fully build before changing the count.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // A third source joins while mounted: the keyed DefaultTabController
    // recreates itself for the new length.
    sourcesSubject.add([one, two, three]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed add in a grid shows a message (#286)', (tester) async {
    registerFallbackValue(const Manga());
    sourcesSubject.add([FakeScrapedSourceExternal(name: 'A')]);
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer(
      (_) async => Success(
        Pagination<Manga>(
          data: const [Manga(id: 'm-1', title: 'Solo Leveling')],
        ),
      ),
    );
    final addToLibraryUseCase = MockAddToLibraryUseCase();
    when(
      () => addToLibraryUseCase.execute(manga: any(named: 'manga')),
    ).thenAnswer((_) async => Error<bool>(Exception('write failed')));
    final locator = GetItServiceLocator()
      ..registerSingleton<SearchMangaUseCase>(searchMangaUseCase)
      ..registerSingleton<ListenMangaFromLibraryUseCase>(
        mockListenMangaFromLibraryUseCase(),
      )
      ..registerSingleton<ListenPrefetchUseCase>(mockListenPrefetchUseCase())
      ..registerSingleton<ListenSearchParameterUseCase>(
        mockListenSearchParameterUseCase(),
      )
      ..registerSingleton<RecrawlUseCase>(MockRecrawlUseCase())
      ..registerSingleton<PrefetchMangaUseCase>(MockPrefetchMangaUseCase())
      ..registerSingleton<PrefetchChapterUseCase>(MockPrefetchChapterUseCase())
      ..registerSingleton<DownloadUseCase>(mockDownloadUseCase())
      ..registerSingleton<RemoveFromLibraryUseCase>(
        MockRemoveFromLibraryUseCase(),
      )
      ..registerSingleton<AddToLibraryUseCase>(addToLibraryUseCase)
      ..registerSingleton<ImagesCacheManager>(_NullCacheManager());

    final cubit = SearchMangaScreenCubit(
      listenSourceUseCase: listenSourcesUseCase,
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        // The grid sizes itself off ResponsiveBreakpoints.
        builder:
            (context, child) => ResponsiveBreakpoints.builder(
              breakpoints: const [
                Breakpoint(start: 0, end: double.infinity, name: MOBILE),
              ],
              child: child ?? const SizedBox.shrink(),
            ),
        home: BlocProvider.value(
          value: cubit,
          child: SearchMangaScreen(
            imagesCacheManager: _NullCacheManager(),
            widgetBuilder: (source, parent) => MangaGridWidget.create(
              locator: locator,
              parent: parent,
              source: source,
              onTapMangaMenu: (_) async => MangaMenu.library,
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    await tester.longPress(find.text('Solo Leveling'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Could not add to library'), findsOneWidget);
  });

  testWidgets('replacing one source rebuilds the tabs (#268)', (tester) async {
    final a = FakeScrapedSourceExternal(name: 'A');
    final b = FakeScrapedSourceExternal(name: 'B');
    final c = FakeScrapedSourceExternal(name: 'C');
    sourcesSubject.add([a, b]);
    final searchMangaUseCase = MockSearchMangaUseCase();
    when(
      () => searchMangaUseCase.execute(
        parameter: any(named: 'parameter'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Success(Pagination<Manga>(data: const [])));

    final cubit = SearchMangaScreenCubit(
      listenSourceUseCase: listenSourcesUseCase,
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
    );
    addTearDown(cubit.close);

    /// Sources searched since the last call, in order.
    List<String?> searched() {
      final verification = verify(
        () => searchMangaUseCase.execute(
          parameter: captureAny(named: 'parameter'),
          useCache: any(named: 'useCache'),
        ),
      );
      return [
        ...verification.captured.map(
          (e) => (e as SourceSearchMangaParameter).source,
        ),
      ];
    }

    Future<void> openTab(String name) async {
      await tester.tap(find.widgetWithText(Tab, name));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: SearchMangaScreen(
            imagesCacheManager: _NullCacheManager(),
            // The same provider shape as MangaGridWidget.create: `create` runs
            // once per element, so a reused element keeps the old source.
            widgetBuilder: (source, parent) => BlocProvider(
              create: (_) => MangaGridWidgetCubit(
                initialState: MangaGridWidgetState(source: source),
                parentCubit: parent,
                listenMangaFromLibraryUseCase:
                    mockListenMangaFromLibraryUseCase(),
                listenSearchParameterUseCase:
                    mockListenSearchParameterUseCase(),
                listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
                searchMangaUseCase: searchMangaUseCase,
                recrawlUseCase: MockRecrawlUseCase(),
                prefetchMangaUseCase: MockPrefetchMangaUseCase(),
                prefetchChapterUseCase: MockPrefetchChapterUseCase(),
                downloadUseCase: mockDownloadUseCase(),
                removeFromLibraryUseCase: MockRemoveFromLibraryUseCase(),
                addToLibraryUseCase: MockAddToLibraryUseCase(),
              )..init(),
              child: BlocBuilder<MangaGridWidgetCubit, MangaGridWidgetState>(
                builder: (_, state) => Text('grid ${state.source?.name}'),
              ),
            ),
          ),
        ),
      ),
    );
    await openTab('B');
    expect(find.text('grid B'), findsOneWidget);
    expect(searched(), ['A', 'B']);

    sourcesSubject.add([a, c]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await openTab('C');

    expect(find.text('grid B'), findsNothing);
    expect(find.text('grid C'), findsOneWidget);
    expect(searched(), contains('C'));
  });
}
