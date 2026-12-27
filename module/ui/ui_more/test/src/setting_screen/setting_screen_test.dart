// SettingScreen: the Security row is there only where the app lock works
// (#301).
//
// Run with: fvm flutter test test/src/setting_screen/setting_screen_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/setting_screen/setting_screen.dart';

void main() {
  Future<int Function()> pumpScreen(WidgetTester tester) async {
    var taps = 0;
    // High, so that every row is built.
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => ResponsiveBreakpoints.builder(
          breakpoints: const [
            Breakpoint(start: 0, end: double.infinity, name: MOBILE),
          ],
          child: child!,
        ),
        home: SettingScreen(onTapSecurityMenu: () => taps++),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('About'), findsOneWidget);
    return () => taps;
  }

  final row = find.widgetWithText(ListTile, 'Security');

  testWidgets(
    'the Security row names what the page has',
    (tester) async {
      final taps = await pumpScreen(tester);

      expect(
        find.descendant(of: row, matching: find.text('App Lock')),
        findsOneWidget,
      );
      expect(find.text('App Lock, Secure Screen'), findsNothing);
      await tester.tap(row);
      expect(taps(), 1);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'no Security row without the app lock',
    (tester) async {
      await pumpScreen(tester);

      expect(row, findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('no General row', (tester) async {
    await pumpScreen(tester);

    expect(find.widgetWithText(ListTile, 'General'), findsNothing);
    expect(find.text('App Language, Notifications'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Appearance'), findsOneWidget);
  });
}
