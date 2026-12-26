// Widget tests for ListWidget errors (issue #322): a failed next page keeps the
// items and shows an error row under them; an error without items replaces the
// list as before. A window that the items do not fill loads the next pages
// without a gesture (issue #320).
//
// Run with: fvm flutter test test/src/widget/base/list_widget_test.dart
import 'package:core_network/core_network.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

import 'paged_host.dart';

Widget _paged(PagedHostState host) {
  return ListWidget<String>(
    itemBuilder: (context, item) => SizedBox(height: 40, child: Text(item)),
    data: host.items,
    hasNext: host.hasNext,
    isLoading: host.isLoading,
    error: host.error,
    onLoadNextPage: host.next,
  );
}

/// A ListWidget under a collapsing header, as on the detail screen.
Widget _nested(PagedHostState host, {required double expandedHeight}) {
  return NestedScrollView(
    headerSliverBuilder: (context, isInnerBoxScrolled) => [
      SliverOverlapAbsorber(
        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        sliver: SliverAppBar(pinned: true, expandedHeight: expandedHeight),
      ),
    ],
    body: Builder(
      builder: (context) => ListWidget<String>(
        itemBuilder: (context, item) {
          return SizedBox(height: 40, child: Text(item));
        },
        absorber: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        data: host.items,
        hasNext: host.hasNext,
        isLoading: host.isLoading,
        error: host.error,
        onLoadNextPage: host.next,
      ),
    ),
  );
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
        builder: (context, child) => ResponsiveBreakpoints.builder(
          breakpoints: const [
            Breakpoint(start: 0, end: double.infinity, name: MOBILE),
          ],
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: ListWidget<String>(
            itemBuilder: (context, item) => Text(item),
            data: data,
            hasNext: hasNext,
            error: error,
            isLoading: false,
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
    wide: const Size(1440, 2400),
    wideCalls: 2,
    onePage: const Size(1440, 1200),
  );

  testWidgets('fills inside a NestedScrollView', (tester) async {
    final host = await pumpPagedHost(
      tester,
      size: const Size(1440, 2400),
      builder: (host) => _nested(host, expandedHeight: 200),
    );
    await pumpFrames(tester);

    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ListWidget<String>),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    // One call for each page after the first, and no more.
    expect(host.calls, host.items.length ~/ 20 - 1);
    expect(host.calls, 2);
  });

  testWidgets('a collapsing header does not ask again', (tester) async {
    final host = await pumpPagedHost(
      tester,
      size: const Size(1440, 2400),
      builder: (host) => _nested(host, expandedHeight: 900),
      answer: PageAnswer.nothingNew,
    );
    await pumpFrames(tester);
    final list = find.byType(ListWidget<String>);
    final height = tester.getSize(list).height;
    expect(host.calls, 1);

    // The finger stays down: the end of a scroll asks too (issue #126), and
    // this case is about the requests without a gesture.
    final gesture = await tester.startGesture(tester.getCenter(list));
    Future<void> move(double step) async {
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(Offset(0, step));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await move(-40);
    // The header collapsed: the list is higher now.
    expect(tester.getSize(list).height, greaterThan(height));
    await move(40);
    await pumpFrames(tester);
    expect(host.calls, 1);

    await gesture.up();
    await pumpFrames(tester);

    // Only the end of the scroll asks again.
    expect(host.calls, 2);
  });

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
        data: List.generate(40, (i) => 'item $i'),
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
