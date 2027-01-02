// Widget tests for MangaReaderScreen's error actions and its title (#205).
//
// Issue #206: a chapter whose source moved away from its stored host fails
// with SourceMovedException. Nothing can be recovered from the dead host, so
// the reader must offer no "Open Debug Browser" (nor Retry / Fix source) for
// it. The debug browser needs a page: an error without one offers "Retry"
// (issue #368).
//
// Issue #324: the screen tells the cubit when a page image is shown, so that
// only a chapter with a shown page counts as read.
//
// The cubit is a mocktail double whose `state` is fixed, so the screen is
// rendered in its error state without the real use cases. A loading page
// animates until it is loaded, so frames are pumped explicitly instead of
// `pumpAndSettle` (CLAUDE.md §6).
//
// Issue #333: a screen on which nothing loads requests no frame.
import 'dart:async';
import 'dart:convert';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_cubit.dart';
import 'package:ui_browse/src/manga_reader_screen/manga_reader_screen_state.dart';
import 'package:ui_common/ui_common.dart';

class _MockCubit extends Mock implements MangaReaderScreenCubit {}

class _MockImagesCacheManager extends Mock implements ImagesCacheManager {}

class _MockLogBox extends Mock implements LogBox {}

class _FakeBuildContext extends Fake implements BuildContext {}

/// A 1x1 transparent PNG.
final kTransparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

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

  /// Renders the reader with [cubit] fixed in an error state for [error], or
  /// with the pages of [chapter] when [error] is null.
  Future<void> pumpReader(
    WidgetTester tester,
    Exception? error, {
    Chapter? chapter,
    ImagesCacheManager? imagesCacheManager,
  }) async {
    when(() => cubit.state).thenReturn(
      MangaReaderScreenState(isLoading: false, error: error, chapter: chapter),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<MangaReaderScreenCubit>.value(
          value: cubit,
          child: MangaReaderScreen(
            imagesCacheManager:
                imagesCacheManager ?? _MockImagesCacheManager(),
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

  testWidgets('a failed page offers the debug browser only', (tester) async {
    await pumpReader(
      tester,
      CloudflareChallengeException('https://host/ch-1'),
    );

    expect(find.text('Open Debug Browser'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  for (final (name, error, chapter) in [
    ('an error without a page', Exception('boom'), null),
    (
      'a script error without a page',
      const SourceScriptException(
        function: 'chapters',
        message: 'no id',
        source: 'Manhua Plus',
      ),
      null,
    ),
    ('a chapter without pages and address', null, const Chapter(id: 'c-1')),
  ]) {
    testWidgets('$name offers Retry, not the debug browser (#368)', (
      tester,
    ) async {
      when(() => cubit.init(useCache: false)).thenAnswer((_) async {});

      await pumpReader(tester, error, chapter: chapter);
      expect(find.text('Open Debug Browser'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pump(const Duration(milliseconds: 200));
      verify(() => cubit.init(useCache: false)).called(1);
    });
  }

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
      ).thenAnswer((_) async {});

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

  testWidgets('a shown page image is reported (#324)', (tester) async {
    const url = 'https://host/1.png';
    // A download that never ends: the page stays in its loading state. The
    // controller stays open, because `close` never completes in the fake
    // time of the test.
    final download = StreamController<FileResponse>();
    final imagesCacheManager = _MockImagesCacheManager();
    when(
      () => imagesCacheManager.getFileStream(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
      ),
    ).thenAnswer((_) => download.stream);

    await pumpReader(
      tester,
      null,
      chapter: const Chapter(images: [url]),
      imagesCacheManager: imagesCacheManager,
    );

    final finder = find.byType(CachedNetworkImage);
    final image = tester.widget<CachedNetworkImage>(finder);
    final context = tester.element(finder);
    verifyNever(() => cubit.onPageShown());

    image.errorWidget!(context, url, Exception('offline'));
    verifyNever(() => cubit.onPageShown());

    final shown = image.imageBuilder!(context, MemoryImage(kTransparentPng))
        as Image;
    verify(() => cubit.onPageShown()).called(1);
    expect(shown.image, isA<MemoryImage>());
    // The same as the image that CachedNetworkImage builds by default.
    expect(shown.filterQuality, image.filterQuality);
    expect(shown.alignment, image.alignment);
    expect(shown.fit, image.fit);
    expect(shown.width, image.width);
    expect(shown.height, image.height);
  });

  testWidgets('the error page requests no frame (#333)', (tester) async {
    await pumpReader(tester, Exception('offline'));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the empty page requests no frame (#333)', (tester) async {
    await pumpReader(tester, null, chapter: const Chapter());
    expect(find.text('Images Empty'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
