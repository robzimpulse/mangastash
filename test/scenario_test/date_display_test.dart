// The date setting in the whole app: stored setting -> widget tree, and the
// way to it in the menus (#120).
//
// Run with: fvm flutter test test/scenario_test/date_display_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/screen/main_screen.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

void main() {
  testScreen(
    'a changed date setting reaches the open screens',
    onRunTest: (locator, $) async {
      DateDisplay shown() {
        return DateDisplayScope.of($.tester.element(find.byType(MainScreen)));
      }

      expect(shown(), const DateDisplay());

      await locator<UpdateDateDisplayUseCase>().updateDateDisplay(
        isRelative: false,
      );
      await $.pump();
      await $.pump();

      expect(shown(), const DateDisplay(isRelative: false));
    },
  );

  testScreen(
    'the menus lead to the date setting and have no Help entry',
    onRunTest: (locator, $) async {
      Future<void> pumpFrames() async {
        for (var i = 0; i < 5; i++) {
          await $.pump(const Duration(milliseconds: 200));
        }
      }

      await $.tester.tap(find.text('More'));
      await pumpFrames();
      expect(find.text('About'), findsOneWidget);
      expect(find.text('Help'), findsNothing);

      await $.tester.tap(find.text('Settings'));
      await pumpFrames();
      await $.tester.tap(find.text('Appearance'));
      await pumpFrames();
      await $.tester.tap(find.text('Relative timestamps'));
      await pumpFrames();

      expect(
        locator<ListenDateDisplayUseCase>().dateDisplayStream.value,
        const DateDisplay(isRelative: false),
      );
    },
  );
}
