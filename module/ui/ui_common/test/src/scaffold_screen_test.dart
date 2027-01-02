// Widget tests for the status bar style of [ScaffoldScreen] (issue #394).
//
// Usage: run from `module/ui/ui_common` with `fvm flutter test`.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  /// The style that the system gets for a page after one with a dark app bar.
  Future<SystemUiOverlayStyle?> pumpPage(
    WidgetTester tester, {
    required Brightness theme,
    PreferredSizeWidget? appBar,
    Color? backgroundColor,
  }) async {
    final data = ThemeData(
      brightness: theme,
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF00677F)),
    );
    for (final page in [
      ScaffoldScreen(
        key: UniqueKey(),
        appBar: AppBar(),
        body: const SizedBox.expand(),
      ),
      ScaffoldScreen(
        key: UniqueKey(),
        appBar: appBar,
        backgroundColor: backgroundColor,
        body: const SizedBox.expand(),
      ),
    ]) {
      await tester.pumpWidget(MaterialApp(theme: data, home: page));
      await tester.pumpAndSettle();
    }
    return SystemChrome.latestStyle;
  }

  for (final theme in Brightness.values) {
    final icons = theme == Brightness.light ? Brightness.dark : Brightness.light;
    testWidgets('a page without an app bar: ${icons.name} icons on the '
        '${theme.name} page', (tester) async {
      final style = await pumpPage(tester, theme: theme);

      // iOS reads the brightness of the background, Android the one of the
      // icons. Without a value, both keep the style of the page before.
      expect(style?.statusBarBrightness, theme);
      expect(style?.statusBarIconBrightness, icons);
    });
  }

  testWidgets('the color of the page wins over the theme', (tester) async {
    final style = await pumpPage(
      tester,
      theme: Brightness.light,
      backgroundColor: Colors.black,
    );

    expect(style?.statusBarBrightness, Brightness.dark);
    expect(style?.statusBarIconBrightness, Brightness.light);
  });

  testWidgets('an app bar keeps its own style', (tester) async {
    final style = await pumpPage(
      tester,
      theme: Brightness.light,
      appBar: AppBar(),
    );

    expect(style?.statusBarBrightness, Brightness.dark);
    expect(style?.statusBarIconBrightness, Brightness.light);
  });
}
