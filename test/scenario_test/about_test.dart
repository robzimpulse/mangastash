// The About page in the whole app: menu entry -> page -> system browser (#302).
//
// Run with: fvm flutter test test/scenario_test/about_test.dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../extension/patrol_tester_extension.dart';

/// Records the links that the app opens.
class _FakeUrlLauncher extends UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return true;
  }
}

void main() {
  testScreen(
    'More leads to the About page and its links',
    onRunTest: (locator, $) async {
      final launcher = _FakeUrlLauncher();
      UrlLauncherPlatform.instance = launcher;

      Future<void> pumpFrames() async {
        for (var i = 0; i < 5; i++) {
          await $.pump(const Duration(milliseconds: 200));
        }
      }

      await $.tester.tap(find.text('More'));
      await pumpFrames();
      await $.tester.tap(find.text('About'));
      await pumpFrames();

      final icon = $.tester.widget<Image>(
        find.descendant(
          of: find.byType(ClipRRect),
          matching: find.byType(Image),
        ),
      );
      expect((icon.image as AssetImage).assetName, 'assets/branding/icon.png');

      await $.tester.tap(find.text('Releases'));
      await pumpFrames();
      expect(launcher.opened, [
        (
          'https://github.com/robzimpulse/mangastash/releases',
          PreferredLaunchMode.externalApplication,
        ),
      ]);
    },
  );

  testWidgets('the app icon is an app asset', (tester) async {
    final data = await tester.runAsync(
      () => rootBundle.load('assets/branding/icon.png'),
    );
    expect(data!.lengthInBytes, greaterThan(0));
  });
}
