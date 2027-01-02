// AppsScreen: the first picture already has the stored theme (#374) and the menu
// of the window (#391).
//
// Run with: fvm flutter test test/screen/apps_screen_test.dart
import 'package:core_storage/core_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/screen/apps_screen.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

void main() {
  testScreen(
    'the first picture is dark in dark mode',
    onSetupTest: (locator) async =>
        locator<SharedPreferencesAsync>().setBool('is_dark_mode', true),
    onRunTest: (locator, $) async {
      // The harness already showed the app for some time, so start it again.
      await $.tester.pumpWidget(AppsScreen(key: UniqueKey(), locator: locator));

      final app = $.tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
    },
  );

  for (final (width, menu) in [
    (400.0, 'bottom_navigation_bar'),
    (800.0, 'left_navigation_rail'),
  ]) {
    testScreen(
      'the first picture of a window $width wide has the $menu',
      onRunTest: (locator, $) async {
        final view = $.tester.view;
        addTearDown(view.reset);
        view.devicePixelRatio = 1;
        view.physicalSize = Size(width, 900);
        await $.tester.pumpWidget(
          AppsScreen(key: UniqueKey(), locator: locator),
        );

        final menus = ['bottom_navigation_bar', 'left_navigation_rail'];
        expect(
          [
            for (final name in menus)
              if (find.byKey(Key(name)).evaluate().isNotEmpty) name,
          ],
          [menu],
        );
      },
    );
  }
}
