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

  group('a window that is not full (issue #320)', () {
    const wide = Size(1440, 2400);
    const phone = Size(390, 700);

    double maxScrollExtent(WidgetTester tester) {
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      return scrollable.position.maxScrollExtent;
    }

    testWidgets('fills a wide window without a gesture', (tester) async {
      final host = await pumpPagedHost(tester, size: wide, builder: _paged);
      await pumpFrames(tester);

      expect(host.items.length, greaterThan(20));
      expect(host.calls, host.items.length ~/ 20 - 1);
      expect(maxScrollExtent(tester), greaterThan(0));
    });

    testWidgets('asks once when the last page is loaded', (tester) async {
      final host = await pumpPagedHost(
        tester,
        size: wide,
        builder: _paged,
        pages: 2,
      );
      await pumpFrames(tester);

      expect(host.calls, 1);
      expect(host.items, hasLength(40));
    });

    testWidgets('asks once when the request fails', (tester) async {
      final host = await pumpPagedHost(
        tester,
        size: wide,
        builder: _paged,
        answer: PageAnswer.error,
      );
      await pumpFrames(tester);

      expect(host.calls, 1);
      expect(host.items, hasLength(20));

      host.answer = PageAnswer.items;
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await pumpFrames(tester);

      // Retry asks for the failed page; then the window fills by itself.
      expect(host.items.length, greaterThan(40));
      expect(host.calls, host.items.length ~/ 20);
      expect(maxScrollExtent(tester), greaterThan(0));
    });

    testWidgets('asks once while the request is in flight', (tester) async {
      final host = await pumpPagedHost(
        tester,
        size: wide,
        builder: _paged,
        answer: PageAnswer.never,
      );
      await pumpFrames(tester);
      host.rebuild();
      await pumpFrames(tester);

      expect(host.calls, 1);
    });

    testWidgets('asks once when the page has no new items', (tester) async {
      final host = await pumpPagedHost(
        tester,
        size: wide,
        builder: _paged,
        answer: PageAnswer.nothingNew,
      );
      await pumpFrames(tester);
      host.rebuild();
      await pumpFrames(tester);

      expect(host.calls, 1);
    });

    testWidgets('a wider window asks again', (tester) async {
      final host = await pumpPagedHost(tester, size: phone, builder: _paged);
      await pumpFrames(tester);
      expect(host.calls, 0);

      tester.view.physicalSize = wide;
      await pumpFrames(tester);

      expect(host.items.length, greaterThan(20));
      expect(host.calls, host.items.length ~/ 20 - 1);
      expect(maxScrollExtent(tester), greaterThan(0));
    });

    testWidgets('a refresh fills the window again', (tester) async {
      final host = await pumpPagedHost(tester, size: wide, builder: _paged);
      await pumpFrames(tester);
      final calls = host.calls;
      final length = host.items.length;
      expect(calls, greaterThan(0));

      await host.refresh(tester);
      await pumpFrames(tester);

      expect(host.calls, calls * 2);
      expect(host.items, hasLength(length));
    });

    testWidgets('a phone asks only at the end', (tester) async {
      final host = await pumpPagedHost(tester, size: phone, builder: _paged);
      await pumpFrames(tester);
      expect(host.calls, 0);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await pumpFrames(tester);

      expect(host.calls, 1);
    });
  });

  testWidgets('fills inside a NestedScrollView', (tester) async {
    final host = await pumpPagedHost(
      tester,
      size: const Size(1440, 2400),
      builder: (host) => NestedScrollView(
        headerSliverBuilder: (context, isInnerBoxScrolled) => [
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            sliver: const SliverAppBar(pinned: true, expandedHeight: 200),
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
      ),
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
}
