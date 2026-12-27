// Widget tests for LibraryMangaScreen: a failed add-by-URL must surface a
// snackbar instead of failing silently (issue #121). Cubit-level behavior is
// covered in library_manga_screen_cubit_test.dart; this file verifies the
// screen wiring.
//
// Run with: fvm flutter test test/src/library_manga_screen/library_manga_screen_test.dart
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/testing.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_browse/src/library_manga_screen/library_manga_screen.dart';
import 'package:ui_browse/src/library_manga_screen/library_manga_screen_cubit.dart';
import 'package:ui_common/ui_common.dart';

import '../../mock/mock.dart';

class MockImagesCacheManager extends Mock implements ImagesCacheManager {}

/// Pumps [frames] of 200ms each. pumpAndSettle times out while something on
/// the screen loads (see CLAUDE.md known blockers).
Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  late MockGetMangaFromUrlUseCase getMangaFromUrlUseCase;
  late MockRemoveFromLibraryUseCase removeFromLibraryUseCase;
  late LibraryMangaScreenCubit cubit;

  setUpAll(() {
    registerFallbackValue(MangaDexSourceExternal());
  });

  setUp(() {
    // Uri.source resolves through the registry bound to the Sources facade
    // (issue #115); bind one that knows the Asura host.
    bindSources([
      FakeScrapedSourceExternal(
        name: 'Asura Scans',
        baseUrl: 'https://asurascans.com',
      ),
    ]);
    getMangaFromUrlUseCase = MockGetMangaFromUrlUseCase();
    removeFromLibraryUseCase = MockRemoveFromLibraryUseCase();
    cubit = LibraryMangaScreenCubit(
      getMangaFromUrlUseCase: getMangaFromUrlUseCase,
      addToLibraryUseCase: MockAddToLibraryUseCase(),
      listenMangaFromLibraryUseCase: mockListenMangaFromLibraryUseCase(),
      prefetchMangaUseCase: MockPrefetchMangaUseCase(),
      listenPrefetchMangaUseCase: mockListenPrefetchUseCase(),
      removeFromLibraryUseCase: removeFromLibraryUseCase,
      prefetchChapterUseCase: MockPrefetchChapterUseCase(),
      downloadUseCase: mockDownloadUseCase(),
      listenSourcesUseCase: mockListenSourcesUseCase(),
      listenSettingDownloadedOnlyUseCase:
          mockListenSettingDownloadedOnlyUseCase(),
      listenDownloadedMangaUseCase: mockListenDownloadedMangaUseCase(),
    );
    addTearDown(cubit.close);
  });

  Future<void> pumpScreen(WidgetTester tester) {
    return tester.pumpWidget(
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
          child: LibraryMangaScreen(
            imagesCacheManager: _NullCacheManager(),
            onTapMangaMenu: (_) async => MangaMenu.library,
          ),
        ),
      ),
    );
  }

  testWidgets('shows a snackbar when the url is unsupported', (tester) async {
    await pumpScreen(tester);

    cubit.add(url: 'not a url');
    await pumpFrames(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      find.textContaining('Failed to add manga: Unsupported manga url'),
      findsOneWidget,
    );
  });

  testWidgets('shows a snackbar when the fetch fails', (tester) async {
    await pumpScreen(tester);
    when(
      () => getMangaFromUrlUseCase.execute(
        source: any(named: 'source'),
        url: any(named: 'url'),
        useCache: any(named: 'useCache'),
      ),
    ).thenAnswer((_) async => Error<Manga>(Exception('network failed')));

    cubit.add(url: 'https://asurascans.com/comics/solo-swordmaster-3ec3b16f');
    await pumpFrames(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    // The "Exception: " prefix is stripped in the message.
    expect(
      find.textContaining('Failed to add manga: network failed'),
      findsOneWidget,
    );
  });

  group('Downloaded Only (#329)', () {
    const emptyText =
        'No downloaded titles\n'
        'Turn off Downloaded Only in More to see all titles.';

    Future<void> show(
      WidgetTester tester, {
      required bool isOn,
      Set<String>? ids,
      String? search,
    }) async {
      await pumpScreen(tester);
      cubit.emit(
        cubit.state.copyWith(
          mangas: const [
            Manga(id: 'm-1', title: 'Solo Leveling'),
            Manga(id: 'm-2', title: 'Berserk'),
          ],
          isDownloadedOnly: isOn,
          downloadedMangaIds: () => ids,
          isSearchActive: search != null,
          mangaTitle: () => search,
        ),
      );
      await pumpFrames(tester);
    }

    testWidgets('on shows a line and the downloaded titles', (tester) async {
      await show(tester, isOn: true, ids: {'m-1'});

      expect(find.text('Downloaded only'), findsOneWidget);
      expect(find.text('Solo Leveling'), findsOneWidget);
      expect(find.text('Berserk'), findsNothing);
    });

    testWidgets('off shows no line and all titles', (tester) async {
      await show(tester, isOn: false);

      expect(find.text('Downloaded only'), findsNothing);
      expect(find.text('Solo Leveling'), findsOneWidget);
      expect(find.text('Berserk'), findsOneWidget);
    });

    testWidgets('no downloads explains the empty library', (tester) async {
      await show(tester, isOn: true, ids: {});

      expect(find.text(emptyText), findsOneWidget);
      expect(find.text('Empty Data'), findsNothing);
    });

    testWidgets('downloads that are not loaded do not look empty', (
      tester,
    ) async {
      await show(tester, isOn: true);

      expect(find.text(emptyText), findsNothing);
      expect(find.byType(MangaItemWidget), findsNothing);
      expect(find.byType(ShimmerLoading), findsWidgets);
    });

    testWidgets('a search without a match keeps the usual text', (
      tester,
    ) async {
      await show(tester, isOn: true, ids: {'m-1'}, search: 'zzz');

      expect(find.text('Empty Data'), findsOneWidget);
      expect(find.text(emptyText), findsNothing);
    });

    testWidgets('large text fits on a small screen', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 3.12;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await show(tester, isOn: true, ids: {});

      expect(tester.takeException(), isNull);
      for (final text in ['Downloaded only', emptyText]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(text),
            matching: find.byType(RichText),
          ),
        );
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicHeight(paragraph.size.width),
          ),
        );
      }
    });
  });

  testWidgets('a failed remove shows a message (#286)', (tester) async {
    registerFallbackValue(const Manga());
    when(
      () => removeFromLibraryUseCase.execute(manga: any(named: 'manga')),
    ).thenAnswer((_) async => Error<bool>(Exception('write failed')));
    await pumpScreen(tester);
    cubit.emit(
      cubit.state.copyWith(
        mangas: const [Manga(id: 'm-1', title: 'Solo Leveling')],
      ),
    );
    await pumpFrames(tester);

    await tester.longPress(find.text('Solo Leveling'));
    await pumpFrames(tester);

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Could not remove from library'), findsOneWidget);
  });

  // Issue #124: closing search only flipped isSearchActive — the field kept
  // its old text, so reopening showed an empty-looking box that still
  // filtered by the previous query.
  testWidgets('closing search clears the field for the next open', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.search));
    await pumpFrames(tester);
    await tester.enterText(find.byType(TextField), 'naruto');
    await pumpFrames(tester);

    await tester.tap(find.byIcon(Icons.close));
    await pumpFrames(tester);

    await tester.tap(find.byIcon(Icons.search));
    await pumpFrames(tester);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, '');
  });

  // Closing the search gave the focus back to the field, so the app asked for
  // the keyboard and hid it again at once (#272).
  testWidgets('closing search does not ask for the keyboard', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byIcon(Icons.search));
    await pumpFrames(tester);
    expect(tester.testTextInput.isVisible, isTrue);

    FocusManager.instance.primaryFocus?.unfocus();
    await pumpFrames(tester);
    expect(tester.testTextInput.isVisible, isFalse);
    tester.testTextInput.log.clear();

    await tester.tap(find.byIcon(Icons.close));
    await pumpFrames(tester);

    expect(
      tester.testTextInput.log.map((e) => e.method),
      isNot(contains('TextInput.show')),
    );
  });

  // Issue #131: the title filter re-ran on every keystroke. Typing now
  // debounces (300ms) through ui_common's Debounce utility.
  testWidgets('typing applies the title filter only after the debounce (#131)', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.search));
    await pumpFrames(tester);

    await tester.enterText(find.byType(TextField), 'naruto');
    // Still inside the debounce window — no filter applied yet.
    await tester.pump(const Duration(milliseconds: 150));
    expect(cubit.state.mangaTitle, isNull);

    // Past the debounce window — the filter applies with the typed value.
    await tester.pump(const Duration(milliseconds: 400));
    expect(cubit.state.mangaTitle, 'naruto');
  });

  // Submitting must apply the filter immediately (no waiting out the
  // debounce) and cancel the pending debounce so it cannot re-fire later.
  testWidgets('submitting applies the filter immediately (#131)', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.search));
    await pumpFrames(tester);

    await tester.enterText(find.byType(TextField), 'naruto');
    await tester.pump(const Duration(milliseconds: 150));

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(cubit.state.mangaTitle, 'naruto');
  });
}

/// [ImagesCacheManager] stand-in that never touches the real cache; the grid
/// renders no items in these tests, so no member is invoked.
class _NullCacheManager extends Mock implements ImagesCacheManager {}
