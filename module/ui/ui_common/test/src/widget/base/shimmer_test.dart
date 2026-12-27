// Widget tests for the shimmer of [ScaffoldScreen]: it draws frames only while
// a [ShimmerLoading] on the screen is loading (#333).
//
// `pumpAndSettle` returns only when no more frames are requested, so it fails
// with a timeout while the shimmer runs.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/src/widget/base/shimmer_area_widget.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  /// Shows one item for each entry of [loading] on a [ScaffoldScreen].
  Future<void> pumpItems(WidgetTester tester, List<bool> loading) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ScaffoldScreen(
          body: Column(
            children: [
              for (final isLoading in loading)
                ShimmerLoading.box(
                  isLoading: isLoading,
                  width: 100,
                  height: 20,
                  child: const Text('loaded'),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// Whether the next frame is already requested.
  bool isAnimating(WidgetTester tester) => tester.binding.hasScheduledFrame;

  testWidgets('a screen without a loading item requests no frame', (
    tester,
  ) async {
    await pumpItems(tester, []);
    await tester.pumpAndSettle();
    expect(isAnimating(tester), isFalse);

    await pumpItems(tester, [false, false]);
    await tester.pumpAndSettle();
    expect(isAnimating(tester), isFalse);
  });

  testWidgets('the shimmer runs until the last item is loaded', (tester) async {
    await pumpItems(tester, [true, true]);
    expect(isAnimating(tester), isTrue);

    await pumpItems(tester, [false, true]);
    expect(isAnimating(tester), isTrue);

    await pumpItems(tester, [false, false]);
    await tester.pumpAndSettle();
    expect(isAnimating(tester), isFalse);

    await pumpItems(tester, [true, false]);
    expect(isAnimating(tester), isTrue);
  });

  testWidgets('the shimmer stops when a loading item is removed', (
    tester,
  ) async {
    await pumpItems(tester, [false, true]);
    expect(isAnimating(tester), isTrue);

    await pumpItems(tester, [false]);
    await tester.pumpAndSettle();
    expect(isAnimating(tester), isFalse);
  });

  testWidgets('the gradient moves while an item loads', (tester) async {
    await pumpItems(tester, [true]);
    final area = tester.state<ShimmerAreaWidgetState>(
      find.byType(ShimmerAreaWidget),
    );
    double position() {
      const bounds = Rect.fromLTWH(0, 0, 100, 100);
      return area.gradient.transform!.transform(bounds)!.getTranslation().x;
    }

    final first = position();
    await tester.pump(const Duration(milliseconds: 100));

    // One pass moves the gradient by twice the width in one second.
    expect(position() - first, moreOrLessEquals(20, epsilon: 0.01));
  });
}
