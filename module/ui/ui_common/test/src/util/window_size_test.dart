// WindowSize: each width has a size class, also between two whole numbers
// (#391).
//
// Run with: fvm flutter test test/src/util/window_size_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  testWidgets('each width has a class', (tester) async {
    final expected = {
      0.0: WindowSize.phone,
      450.0: WindowSize.phone,
      450.6: WindowSize.tablet,
      800.0: WindowSize.tablet,
      800.5: WindowSize.desktop,
      1280.0: WindowSize.desktop,
      1280.5: WindowSize.large,
      5000.0: WindowSize.large,
    };
    late WindowSize size;

    for (final MapEntry(key: width, value: result) in expected.entries) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: Size(width, 900)),
          child: Builder(
            builder: (context) {
              size = WindowSize.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(size, result, reason: '$width');
    }
  });
}
