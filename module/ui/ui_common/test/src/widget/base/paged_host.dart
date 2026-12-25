// PagedHost: a stateful test host that pages a GridWidget or ListWidget as a
// cubit does (issue #320): 20 items for each page, an answer after 100 ms, and
// calls in flight are ignored. Used by the fill-the-window tests.
//
// Usage: `final host = await pumpPagedHost(tester, size: ..., builder: ...)`,
// then `await pumpFrames(tester)` and read `host.calls` and `host.items`.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

/// How [PagedHostState] answers a request for the next page.
enum PageAnswer { items, error, nothingNew, never }

/// Builds the widget under test from the state of the host.
typedef PagedBuilder = Widget Function(PagedHostState host);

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

  /// Builds the host again with the same state.
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.builder(this);
}
