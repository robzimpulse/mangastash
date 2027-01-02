// MainScreen: "Yes" in the question of the back button closes the app through
// the system, which keeps its process (#367). The menu is right in the first
// picture after a rotation (#391).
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
          home: MainScreen(
            index: 0,
            onTapClosedApps: () async => answer,
            child: const SizedBox(),
          ),
        ),
      );

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(calls.where((e) => e == 'SystemNavigator.pop'), hasLength(closes));
    });
  }

  testWidgets('the menu follows a rotation at once (#391)', (tester) async {
    final side = find.byKey(const Key('left_navigation_rail'));
    final bottom = find.byKey(const Key('bottom_navigation_bar'));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpWidget(
      const MaterialApp(home: MainScreen(index: 0, child: SizedBox())),
    );
    expect(side, findsNothing);
    expect(bottom, findsOneWidget);

    tester.view.physicalSize = const Size(800, 400);
    await tester.pump();
    expect(side, findsOneWidget);
    expect(bottom, findsNothing);

    tester.view.physicalSize = const Size(400, 800);
    await tester.pump();
    expect(side, findsNothing);
    expect(bottom, findsOneWidget);
  });
}
