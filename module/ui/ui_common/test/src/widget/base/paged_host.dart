// PagedHost: a stateful test host that pages a GridWidget or ListWidget as a
// cubit does (issue #320): 20 items for each page, an answer after 100 ms, and
// calls in flight are ignored. It also holds the cases that both widgets
// share.
//
// Usage: call [testFillsWindow] in `main`, or `final host = await pumpPagedHost(tester, size: ..., builder: ...)`,
// then `await pumpFrames(tester)` and read `host.calls` and `host.items`.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

/// How [PagedHostState] answers a request for the next page.
enum PageAnswer { items, error, nothingNew, never }

/// Builds the widget under test from the state of the host.
typedef PagedBuilder = Widget Function(PagedHostState host);

/// The cases of issue #320 that GridWidget and ListWidget share. [builder]
/// builds the widget under test. [wideCalls] requests fill a window of size
/// [wide], and one request fills a window of size [onePage].
void testFillsWindow(
  PagedBuilder builder, {
  required Size wide,
  required int wideCalls,
  required Size onePage,
}) {
  group('a window that is not full (issue #320)', () {
    const phone = Size(390, 700);

    double maxScrollExtent(WidgetTester tester) {
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      return scrollable.position.maxScrollExtent;
    }

    testWidgets('fills a wide window without a gesture', (tester) async {
      final host = await pumpPagedHost(tester, size: wide, builder: builder);
      await pumpFrames(tester);

      expect(host.calls, wideCalls);
      expect(host.items, hasLength(20 * (wideCalls + 1)));
      expect(maxScrollExtent(tester), greaterThan(0));
    });

    testWidgets('asks once when the last page is loaded', (tester) async {
      final host = await pumpPagedHost(
        tester,
        size: wide,
        builder: builder,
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
        builder: builder,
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
        builder: builder,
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
        builder: builder,
        answer: PageAnswer.nothingNew,
      );
      await pumpFrames(tester);
      host.rebuild();
      await pumpFrames(tester);

      expect(host.calls, 1);
    });

    testWidgets('a wider window asks again', (tester) async {
      final host = await pumpPagedHost(tester, size: phone, builder: builder);
      await pumpFrames(tester);
      expect(host.calls, 0);

      tester.view.physicalSize = wide;
      await pumpFrames(tester);

      expect(host.items.length, greaterThan(20));
      expect(host.calls, host.items.length ~/ 20 - 1);
      expect(maxScrollExtent(tester), greaterThan(0));
    });

    testWidgets('a refresh fills the window again', (tester) async {
      final host = await pumpPagedHost(tester, size: wide, builder: builder);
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
      final host = await pumpPagedHost(tester, size: phone, builder: builder);
      await pumpFrames(tester);
      expect(host.calls, 0);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await pumpFrames(tester);

      expect(host.calls, 1);
    });

    testWidgets('new items without an empty frame fill it again', (
      tester,
    ) async {
      final host = await pumpPagedHost(tester, size: onePage, builder: builder);
      await pumpFrames(tester);
      expect(host.calls, 1);
      expect(host.items, hasLength(40));

      host.swap();
      await pumpFrames(tester);

      expect(host.calls, 2);
      expect(host.items, hasLength(40));
      expect(maxScrollExtent(tester), greaterThan(0));
    });
  });
}

/// Pumps a [PagedHost] in a window of [size] logical pixels, with the
/// breakpoints of the app.
Future<PagedHostState> pumpPagedHost(
  WidgetTester tester, {
  required Size size,
  required PagedBuilder builder,
  int pages = 10,
  PageAnswer answer = PageAnswer.items,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => ResponsiveBreakpoints.builder(
        breakpoints: const [
          Breakpoint(start: 0, end: 450, name: MOBILE),
          Breakpoint(start: 451, end: 800, name: TABLET),
          Breakpoint(start: 801, end: 1280, name: DESKTOP),
          Breakpoint(start: 1281, end: double.infinity, name: '4K'),
        ],
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: PagedHost(builder: builder, pages: pages, answer: answer),
      ),
    ),
  );
  return tester.state<PagedHostState>(find.byType(PagedHost));
}

/// Pumps 30 frames of 50 ms: enough for some pages. `pumpAndSettle` does not
/// work here because of the endless animations.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The host widget; see the file comment above.
class PagedHost extends StatefulWidget {
  const PagedHost({
    super.key,
    required this.builder,
    required this.pages,
    required this.answer,
  });

  final PagedBuilder builder;

  final int pages;

  final PageAnswer answer;

  @override
  State<PagedHost> createState() => PagedHostState();
}

/// The paging state that the widget under test shows.
class PagedHostState extends State<PagedHost> {
  /// Each call of `onLoadNextPage`, the ignored ones too.
  int calls = 0;

  List<String> items = _page(0);

  bool isLoading = false;

  Exception? error;

  late PageAnswer answer = widget.answer;

  int _loadedPages = 1;

  bool _isInFlight = false;

  bool get hasNext => _loadedPages < widget.pages;

  static List<String> _page(int page) {
    return List.generate(20, (i) => 'item ${page * 20 + i}');
  }

  /// Asks for the next page.
  void next() {
    calls++;
    if (_isInFlight || !hasNext) return;
    _isInFlight = true;
    setState(() => error = null);
    if (answer == PageAnswer.never) return;
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      _isInFlight = false;
      setState(() {
        switch (answer) {
          case PageAnswer.items:
            items = [...items, ..._page(_loadedPages++)];
          case PageAnswer.error:
            error = Exception('boom');
          case PageAnswer.nothingNew:
          case PageAnswer.never:
            items = [...items];
        }
      });
    });
  }

  /// Drops the items and loads the first page again, as pull to refresh does.
  Future<void> refresh(WidgetTester tester) async {
    setState(() {
      items = [];
      isLoading = true;
      _loadedPages = 1;
    });
    await tester.pump(const Duration(milliseconds: 100));
    setState(() {
      items = _page(0);
      isLoading = false;
    });
  }

  /// Shows the first page of a new list, with other items and no empty frame,
  /// as a search that the cache answers does.
  void swap() {
    setState(() {
      items = List.generate(20, (i) => 'other $i');
      _loadedPages = 1;
    });
  }

  /// Builds the host again with the same state.
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.builder(this);
}
