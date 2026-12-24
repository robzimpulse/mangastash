// The way to the automatic library update in the menus of the whole app, and
// its effect on the stored setting (#299).
//
// Run with: fvm flutter test test/scenario_test/library_update_test.dart
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

void main() {
  testScreen(
    'the menus lead to the library update setting',
    onRunTest: (locator, $) async {
      Future<void> pumpFrames() async {
        for (var i = 0; i < 5; i++) {
          await $.pump(const Duration(milliseconds: 200));
        }
      }

      await $.tester.tap(find.text('More'));
      await pumpFrames();
      await $.tester.tap(find.text('Settings'));
      await pumpFrames();
      final row = find.widgetWithText(ListTile, 'Library');
      expect(
        find.descendant(of: row, matching: find.text('Global Update')),
        findsOneWidget,
      );
      expect(find.text('Categories, Global Update'), findsNothing);

      await $.tester.tap(row);
      await pumpFrames();
      await $.tester.tap(find.text('Update automatically'));
      await pumpFrames();

      expect(
        locator<ListenLibraryUpdateUseCase>().libraryUpdateStream.value,
        const LibraryUpdateSetting(isEnabled: true),
      );
    },
  );
}
