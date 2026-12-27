// General settings removal in the whole app: Settings has no General row, and
// the removed paths fall through to Path Not Found (#330).
//
// Run with: fvm flutter test test/scenario_test/general_settings_removed_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

void main() {
  testScreen(
    'Settings has no General entry and shows Appearance',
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

      expect(find.widgetWithText(ListTile, 'General'), findsNothing);
      expect(find.text('App Language, Notifications'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Appearance'), findsOneWidget);
    },
  );

  testScreen(
    'dates and chapter languages work without a locale manager',
    onRunTest: (locator, $) async {
      expect(
        DateDisplayFormat.dayMonthName.format(DateTime(2026, 12, 26)),
        '26 Dec 2026',
      );
      expect(Language.fromCode('zh-hk'), Language.zhHant);
    },
  );

  for (final path in const [
    '/setting/general',
    '/setting/language',
    '/setting/country',
  ]) {
    testScreen(
      'removed path $path shows Path Not Found',
      onRunTest: (locator, $) async {
        $.tester.element(find.text('More')).go(path);
        for (var i = 0; i < 5; i++) {
          await $.pump(const Duration(milliseconds: 200));
        }

        expect(find.textContaining('Path Not Found'), findsOneWidget);
      },
    );
  }
}
