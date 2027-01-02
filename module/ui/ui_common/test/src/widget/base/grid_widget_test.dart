// Widget tests for GridWidget errors (issue #322): a failed next page keeps the
// items and shows an error row under them; an error without items replaces the
// list as before. A window that the items do not fill loads the next pages
// without a gesture (issue #320). The first picture has the columns of the
// window (issue #391). The columns follow the width of the grid and the text
// size (issue #396).
//
// Run with: fvm flutter test test/src/widget/base/grid_widget_test.dart
import 'package:core_network/core_network.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

import 'paged_host.dart';

Widget _paged(PagedHostState host) {
  return GridWidget<String>(
    itemBuilder: (context, item) => Text(item),
    data: host.items,
    hasNext: host.hasNext,
    isLoading: host.isLoading,
    error: host.error,
    onLoadNextPage: host.next,
  );
}

/// Doubles a small font size and leaves a large one, as Android 14 does.
class _AndroidTextScaler extends TextScaler {
  const _AndroidTextScaler();

  @override
  double scale(double fontSize) => fontSize < 30 ? fontSize * 2 : fontSize;

  @override
  double get textScaleFactor => 2;
}

void main() {
  late int nextPageCalls;
  late int refreshCalls;
  late List<String> recrawled;
  late List<FixSourceTarget> fixed;

  setUp(() {
    nextPageCalls = 0;
    refreshCalls = 0;
    recrawled = [];
    fixed = [];
  });

  Future<void> pumpWidget(
    WidgetTester tester, {
    required Exception error,
    List<String> data = const ['a', 'b'],
    bool hasNext = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GridWidget<String>(
            itemBuilder: (context, item) => Text(item),
            data: data,
            hasNext: hasNext,
            error: error,
            onLoadNextPage: () => nextPageCalls++,
            onRefresh: () async => refreshCalls++,
            onTapRecrawl: recrawled.add,
            onTapFixSource: fixed.add,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the first picture has the columns of the window (#391)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final (width, columns) in [(400.0, 3), (800.0, 5), (1200.0, 8)]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: GridWidget<String>(
              itemBuilder: (context, item) => Text(item),
              data: [for (var i = 0; i < 24; i++) '$i'],
              isLoading: false,
            ),
          ),
        ),
      );

      final top = tester.getTopLeft(find.text('0')).dy;
      expect(tester.getTopLeft(find.text('${columns - 1}')).dy, top);
      expect(tester.getTopLeft(find.text('$columns')).dy, greaterThan(top));
    }
  });

  testWidgets('the columns follow the free width and the text size (#396)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    for (final isLoading in [false, true]) {
      for (final (width, side, scale, columns) in [
        // An iPhone: normal, smaller, larger and the largest text.
        (402.0, 0.0, 1.0, 3),
        (402.0, 0.0, 0.82, 3),
        (402.0, 0.0, 1.35, 2),
        (402.0, 0.0, 3.12, 2),
        // In landscape, the menu and the safe areas take 205 points.
        (874.0, 205.0, 1.0, 5),
        (874.0, 205.0, 3.12, 3),
        // One point more must not make the cards much smaller.
        (1280.0, 82.0, 1.0, 8),
        (1281.0, 82.0, 1.0, 8),
      ]) {
        tester.view.physicalSize = Size(width, 900);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
              body: Row(
                children: [
                  SizedBox(width: side),
                  Expanded(
                    child: GridWidget<String>(
                      itemBuilder: (context, item) => const SizedBox.expand(),
                      data: [for (var i = 0; i < 24; i++) '$i'],
                      isLoading: isLoading,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final grid = tester.renderObject<RenderSliverGrid>(
          find.byType(SliverGrid),
        );
        final layout = grid.gridDelegate.getLayout(grid.constraints);
        expect(
          (layout as SliverGridRegularTileLayout).crossAxisCount,
          columns,
          reason: 'width $width, menu $side, text $scale, loading $isLoading',
        );
      }
    }
  });

  testWidgets('the columns follow the text size of Android (#396)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const _AndroidTextScaler()),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: GridWidget<String>(
            itemBuilder: (context, item) => const SizedBox.expand(),
            data: const ['a', 'b', 'c'],
          ),
        ),
      ),
    );

    final grid = tester.renderObject<RenderSliverGrid>(find.byType(SliverGrid));
    final layout = grid.gridDelegate.getLayout(grid.constraints);
    expect((layout as SliverGridRegularTileLayout).crossAxisCount, 2);
  });

  testWidgets('a failed next page keeps the items', (tester) async {
    await pumpWidget(tester, error: Exception('boom'));

    expect(find.text('a'), findsOneWidget);
    expect(find.text('b'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Retry'));

    expect(nextPageCalls, 1);
    expect(refreshCalls, 0);
  });

  testWidgets('the row offers the debug browser and Fix source', (tester) async {
    await pumpWidget(
      tester,
      error: FailedParsingHtmlException(
        'https://example.com',
        source: 'Scraped',
        parser: 'search',
      ),
    );

    expect(find.text('a'), findsOneWidget);
    await tester.tap(find.text('Open Debug Browser'));
    await tester.tap(find.text('Fix source'));

    expect(recrawled, ['https://example.com']);
    expect(fixed, const [
      FixSourceTarget(
        sourceName: 'Scraped',
        function: 'search',
        url: 'https://example.com',
      ),
    ]);
  });

  testWidgets('an error without items looks as before', (tester) async {
    await pumpWidget(tester, data: const [], error: Exception('boom'));

    expect(find.textContaining('boom'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    await pumpWidget(
      tester,
      data: const [],
      error: const SourceScriptException(
        function: 'search',
        message: 'page did not load',
        loadFailed: true,
      ),
    );
    await tester.tap(find.text('Retry'));

    expect(refreshCalls, 1);
    expect(nextPageCalls, 0);
  });

  testWidgets('no Retry without a next page', (tester) async {
    await pumpWidget(tester, hasNext: false, error: Exception('boom'));

    expect(find.text('a'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testFillsWindow(
    _paged,
    wide: const Size(2560, 1000),
    wideCalls: 3,
    onePage: const Size(2560, 600),
  );

  group('a scroll while an error shows, on a phone', () {
    Future<void> pumpFrames(WidgetTester tester) async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    setUp(() {
      final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views
          .single;
      view.devicePixelRatio = 1;
      view.physicalSize = const Size(390, 700);
      addTearDown(view.reset);
    });

    testWidgets('the error row stays at the end of the list', (tester) async {
      await pumpWidget(
        tester,
        data: List.generate(20, (i) => 'item $i'),
        error: FailedParsingHtmlException(
          'https://example.com',
          source: 'Scraped',
          parser: 'search',
        ),
      );

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -3000),
        3000,
      );
      await pumpFrames(tester);

      expect(nextPageCalls, 0);
      await tester.tap(find.text('Fix source'));
      await tester.tap(find.text('Retry'));
      expect(fixed, hasLength(1));
      expect(nextPageCalls, 1);
    });

    testWidgets('a drag on a failed first page asks nothing', (tester) async {
      await pumpWidget(tester, data: const [], error: Exception('boom'));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await pumpFrames(tester);

      expect(nextPageCalls, 0);
      expect(find.textContaining('boom'), findsOneWidget);
    });
  });
}
