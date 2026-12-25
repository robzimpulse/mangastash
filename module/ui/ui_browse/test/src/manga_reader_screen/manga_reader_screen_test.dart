// Widget tests for MangaReaderScreen's error actions and its title (#205).
//
// Issue #206: a chapter whose source moved away from its stored host fails
// with SourceMovedException. Nothing can be recovered from the dead host, so
// the reader must offer no "Open Debug Browser" (nor Retry / Fix source) for
// it, while any other load error keeps the debug-browser action.
//
// The cubit is a mocktail double whose `state` is fixed, so the screen is
// rendered in its error state without the real use cases. ScaffoldScreen
// animates forever (shimmer, indeterminate progress), so frames are pumped
// explicitly instead of `pumpAndSettle` (CLAUDE.md §6).
import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_cubit.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_state.dart';

class _MockCubit extends Mock implements MangaReaderScreenCubit {}

class _MockImagesCacheManager extends Mock implements ImagesCacheManager {}

class _MockLogBox extends Mock implements LogBox {}

class _FakeBuildContext extends Fake implements BuildContext {}

void main() {
  late _MockCubit cubit;

  setUpAll(() {
    registerFallbackValue(_FakeBuildContext());
  });

  setUp(() {
    cubit = _MockCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.close()).thenAnswer((_) async {});
  });

  /// Renders the reader with [cubit] fixed in an error state for [error].
  Future<void> pumpReader(
    WidgetTester tester,
    Exception error, {
    Chapter? chapter,
  }) async {
    when(() => cubit.state).thenReturn(
      MangaReaderScreenState(isLoading: false, error: error, chapter: chapter),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<MangaReaderScreenCubit>.value(
          value: cubit,
          child: MangaReaderScreen(
            imagesCacheManager: _MockImagesCacheManager(),
            logBox: _MockLogBox(),
            onTapFixSource: (_) {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('the title names a chapter without a number (#205)', (
    tester,
  ) async {
    await pumpReader(
      tester,
      Exception('boom'),
      chapter: const Chapter(title: 'Vol 1'),
    );

    expect(find.text('Vol 1'), findsOneWidget);
  });

  testWidgets('the title has no null without a chapter (#205)', (tester) async {
    await pumpReader(tester, Exception('boom'));

    expect(find.text('Chapter'), findsOneWidget);
  });

  testWidgets('a moved-source error offers no debug browser (#206)', (
    tester,
  ) async {
    const error = SourceMovedException(
      sourceName: 'Weeb Central',
      host: 'weebcentral.com',
    );

    await pumpReader(tester, error);

    expect(find.text(error.toString()), findsOneWidget);
    expect(find.text('Open Debug Browser'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Fix source'), findsNothing);
  });

  testWidgets('any other load error still offers the debug browser', (
    tester,
  ) async {
    await pumpReader(tester, Exception('boom'));

    expect(find.text('Open Debug Browser'), findsOneWidget);
  });

  testWidgets(
    'an empty chapter offers Retry and Open Debug Browser, not Fix source (#247)',
    (tester) async {
      const url = 'https://manhuaplus.com/manga/x/ch-1/';
      const error = EmptyChapterException(url, source: 'Manhua Plus');
      when(() => cubit.init(useCache: false)).thenAnswer((_) async {});
      when(
        () => cubit.recrawl(
          context: any(named: 'context'),
          url: url,
        ),
      ).thenReturn(null);

      await pumpReader(tester, error);

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Open Debug Browser'), findsOneWidget);
      expect(find.text('Fix source'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pump(const Duration(milliseconds: 200));
      verify(() => cubit.init(useCache: false)).called(1);

      await tester.tap(find.text('Open Debug Browser'));
      await tester.pump(const Duration(milliseconds: 200));
      verify(
        () => cubit.recrawl(
          context: any(named: 'context'),
          url: url,
        ),
      ).called(1);
    },
  );

  testWidgets(
    'a missing reader container script error still offers Fix source, not Retry (#247)',
    (tester) async {
      const error = SourceScriptException(
        function: 'images',
        message: 'Reader container not found: div.reading-content',
        source: 'Manhua Plus',
        url: 'https://manhuaplus.com/manga/x/ch-1/',
      );

      await pumpReader(tester, error);

      expect(find.text('Fix source'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets('the reader error scrolls (#268)', (tester) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    when(() => cubit.init(useCache: false)).thenAnswer((_) async {});

    await pumpReader(
      tester,
      SourceScriptException(
        function: 'images',
        message: List.generate(60, (index) => 'line $index').join('\n'),
        source: 'Manhua Plus',
        url: 'https://manhuaplus.com/manga/x/ch-1/',
        loadFailed: true,
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Retry'));

    verify(() => cubit.init(useCache: false)).called(1);
  });
}
