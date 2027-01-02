// MainScreen: "Yes" in the question of the back button closes the app through
// the system, which keeps its process (#367).
//
// Run with: fvm flutter test test/screen/main_screen_test.dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/screen/main_screen.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  for (final (answer, closes) in [(true, 1), (false, 0), (null, 0)]) {
    testWidgets('the answer $answer closes the app $closes times', (
      tester,
    ) async {
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ResponsiveBreakpoints.builder(
            breakpoints: const [Breakpoint(start: 0, end: 5000, name: MOBILE)],
            child: MainScreen(
              index: 0,
              onTapClosedApps: () async => answer,
              child: const SizedBox(),
            ),
          ),
        ),
      );

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(calls.where((e) => e == 'SystemNavigator.pop'), hasLength(closes));
    });
  }
}
