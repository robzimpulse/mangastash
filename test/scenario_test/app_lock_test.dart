// The app lock in the whole app: a locked start (#301).
//
// Run with: fvm flutter test test/scenario_test/app_lock_test.dart
import 'dart:async';

import 'package:core_storage/core_storage.dart';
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

      // The harness starts the services outside the test's fake clock, so the
      // answer only arrives there.
      await $.tester.runAsync(() async {
        localAuth.answer.complete(true);
        await pumpEventQueue();
      });
      for (var i = 0; i < 5; i++) {
        await $.pump(const Duration(milliseconds: 200));
      }

      expect(find.text('Mangastash is locked'), findsNothing);
      expect(find.text('More'), findsOneWidget);
    },
  );
}
