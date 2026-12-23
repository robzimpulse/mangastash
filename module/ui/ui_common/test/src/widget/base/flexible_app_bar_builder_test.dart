// Widget tests for [FlexibleAppBarBuilder]'s collapse progress.
//
// On a short (landscape) viewport the expanded height of an app bar can be no
// more than its collapsed height. The progress was then a division by zero or
// by a negative number, and an expanded bar reported itself as collapsed
// (issue #268).
//
// Usage: run from `module/ui/ui_common` with `fvm flutter test`.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

/// Settings that can hold any extents: the asserts of the real class reject
/// `minExtent > maxExtent`, but only in debug builds. [runtimeType] stays the
/// real one because the lookup is by exact type.
class _Settings extends FlexibleSpaceBarSettings {
  const _Settings({
    required this.minExtent,
    required this.maxExtent,
    required this.currentExtent,
    required super.child,
  }) : super(toolbarOpacity: 1, minExtent: 0, maxExtent: 0, currentExtent: 0);

  @override
  // ignore: overridden_fields
  final double minExtent;

  @override
  // ignore: overridden_fields
  final double maxExtent;

  @override
  // ignore: overridden_fields
  final double currentExtent;

  @override
  Type get runtimeType => FlexibleSpaceBarSettings;
}

void main() {
  Future<double> pumpProgress(
    WidgetTester tester, {
    required double minExtent,
    required double maxExtent,
    required double currentExtent,
  }) async {
    late double result;
    await tester.pumpWidget(
      _Settings(
        minExtent: minExtent,
        maxExtent: maxExtent,
        currentExtent: currentExtent,
        child: FlexibleAppBarBuilder(
          builder: (context, progress) {
            result = progress;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return result;
  }

  testWidgets('progress is 0 when both extents are equal (#268)', (
    tester,
  ) async {
    final progress = await pumpProgress(
      tester,
      minExtent: 100,
      maxExtent: 100,
      currentExtent: 100,
    );

    expect(progress, 0);
  });

  testWidgets('progress is 0 when minExtent is above maxExtent (#268)', (
    tester,
  ) async {
    final progress = await pumpProgress(
      tester,
      minExtent: 160,
      maxExtent: 100,
      currentExtent: 160,
    );

    expect(progress, 0);
  });

  testWidgets('progress follows the collapse between the extents', (
    tester,
  ) async {
    final progress = await pumpProgress(
      tester,
      minExtent: 100,
      maxExtent: 200,
      currentExtent: 125,
    );

    expect(progress, 0.75);
  });
}
