// Widget tests for the top spacer of [GridWidget] and [ListWidget] inside a
// NestedScrollView: it must follow the overlap handle, because the pinned
// height of the app bar changes after the first frame (rotation, safe area).
// A stale spacer leaves the first item under the header (issue #268).
//
// Usage: run from `module/ui/ui_common` with `fvm flutter test`.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

/// Pinned header with one fixed height.
class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HeaderDelegate(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return const SizedBox.expand();
  }

  @override
  bool shouldRebuild(_HeaderDelegate oldDelegate) {
    return oldDelegate.height != height;
  }
}

void main() {
  late ValueNotifier<double> height;

  setUp(() {
    height = ValueNotifier(100);
    addTearDown(height.dispose);
  });

  Widget grid(SliverOverlapAbsorberHandle handle) {
    return GridWidget<String>(
      absorber: handle,
      data: const ['first'],
      itemBuilder: (context, data) => Text(data),
    );
  }

  Widget list(SliverOverlapAbsorberHandle handle) {
    return ListWidget<String>(
      absorber: handle,
      isLoading: false,
      data: const ['first'],
      itemBuilder: (context, data) => Text(data),
    );
  }

  /// Hosts [child] without a NestedScrollView, for the tests that drive the
  /// handle themselves.
  Widget app(Widget child) {
    return MaterialApp(
      builder: (context, child) => ResponsiveBreakpoints.builder(
        breakpoints: const [
          Breakpoint(start: 0, end: double.infinity, name: MOBILE),
        ],
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(body: child),
    );
  }

  /// Pumps [body] under a pinned header whose height is [height]. Only the
  /// header rebuilds when it changes.
  Future<void> pumpNested(
    WidgetTester tester,
    Widget Function(SliverOverlapAbsorberHandle) body,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ResponsiveBreakpoints.builder(
          breakpoints: const [
            Breakpoint(start: 0, end: double.infinity, name: MOBILE),
          ],
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverOverlapAbsorber(
                handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                  context,
                ),
                sliver: ValueListenableBuilder(
                  valueListenable: height,
                  builder: (context, value, _) => SliverPersistentHeader(
                    pinned: true,
                    delegate: _HeaderDelegate(value),
                  ),
                ),
              ),
            ],
            body: Builder(
              builder: (context) => body(
                NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  for (final (name, body) in [('GridWidget', grid), ('ListWidget', list)]) {
    testWidgets('$name moves its first item with the app bar (#268)', (
      tester,
    ) async {
      await pumpNested(tester, body);
      final before = tester.getTopLeft(find.text('first')).dy;
      expect(before, greaterThanOrEqualTo(100));

      height.value = 160;
      await tester.pump();
      await tester.pump();

      expect(tester.getTopLeft(find.text('first')).dy, before + 60);
    });

    testWidgets('$name follows a replaced handle, not the old one (#268)', (
      tester,
    ) async {
      final first = _FakeHandle(100);
      final second = _FakeHandle(160);
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      await tester.pumpWidget(app(body(first)));
      expect(first.listeners, 1);
      final before = tester.getTopLeft(find.text('first')).dy;

      await tester.pumpWidget(app(body(second)));
      expect(first.listeners, 0);
      expect(second.listeners, 1);
      expect(tester.getTopLeft(find.text('first')).dy, before + 60);

      await tester.pumpWidget(app(const SizedBox.shrink()));
      expect(second.listeners, 0);
    });

    testWidgets('$name ignores a notification of its last frame (#268)', (
      tester,
    ) async {
      final handle = _FakeHandle(100);
      addTearDown(handle.dispose);
      await tester.pumpWidget(app(body(handle)));

      handle.layoutExtent = 160;
      handle.notifyListeners();
      await tester.pumpWidget(app(const SizedBox.shrink()));

      expect(tester.takeException(), isNull);
    });
  }
}

/// Overlap handle with a settable extent that counts its listeners.
class _FakeHandle extends SliverOverlapAbsorberHandle {
  _FakeHandle(this.layoutExtent);

  @override
  double? layoutExtent;

  int listeners = 0;

  @override
  void notifyListeners() => super.notifyListeners();

  @override
  void addListener(VoidCallback listener) {
    listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners--;
    super.removeListener(listener);
  }
}
