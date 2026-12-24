// The app lock in the whole app: a locked start, and the way to its switch in
// the menus (#301).
//
// Run with: fvm flutter test test/scenario_test/app_lock_test.dart
import 'dart:async';

import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:core_storage/core_storage.dart';
import 'package:feature_more/feature_more.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

/// Records each question and waits for the [answer] of the test.
class _FakeLocalAuth extends LocalAuthPlatform {
  final questions = <String>[];
  final answer = Completer<bool>();

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    required Iterable<AuthMessages> authMessages,
    AuthenticationOptions options = const AuthenticationOptions(),
  }) {
    questions.add(localizedReason);
    return answer.future;
  }
}

void main() {
  late _FakeLocalAuth localAuth;

  setUp(() => LocalAuthPlatform.instance = localAuth = _FakeLocalAuth());

  /// Outside the test's fake clock, because the answer was created there.
  Future<void> succeed(WidgetTester tester) => tester.runAsync(() async {
    localAuth.answer.complete(true);
    await pumpEventQueue();
  });

  testScreen(
    'a locked app opens after the answer',
    onSetupTest: (locator) async {
      // A device sends it at the start; without it nothing is asked.
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await locator<SharedPreferencesAsync>().setBool('app_lock_enabled', true);
    },
    onRunTest: (locator, $) async {
      expect(find.text('Mangastash is locked'), findsOneWidget);
      expect(find.text('More'), findsNothing);
      expect(localAuth.questions, ['Unlock Mangastash']);

      await succeed($.tester);
      for (var i = 0; i < 5; i++) {
        await $.pump(const Duration(milliseconds: 200));
      }

      expect(find.text('Mangastash is locked'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    },
  );

  testScreen(
    'the menus lead to the switch',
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
      await $.tester.tap(find.widgetWithText(ListTile, 'Security'));
      await pumpFrames();
      await $.tester.tap(find.text('App lock'));
      await pumpFrames();
      expect(localAuth.questions, ['Turn on the app lock']);
      await succeed($.tester);
      await pumpFrames();

      expect(
        locator<ListenAppLockUseCase>().appLockStream.value,
        const AppLock(isEnabled: true),
      );
    },
  );

  testScreen(
    'no Security page on Linux',
    onSetupTest: (locator) async =>
        debugDefaultTargetPlatformOverride = TargetPlatform.linux,
    onRunTest: (locator, $) async {
      $.tester.element(find.text('More')).go(MoreRoutePath.security);
      for (var i = 0; i < 5; i++) {
        await $.pump(const Duration(milliseconds: 200));
      }

      expect(find.textContaining('Path Not Found'), findsOneWidget);
    },
  );
}
