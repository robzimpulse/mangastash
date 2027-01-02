// AppLockManager: the setting of the app lock, when it locks and when it asks
// (#301). The state of the app is sent like the engine does, because Flutter
// adds the steps between two states, and mistakes hide in those steps.
//
// Run with: fvm flutter test test/src/manager/app_lock_manager_test.dart
import 'dart:async';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_environment/src/manager/app_lock_manager.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';

class _MockStorage extends Mock implements SharedPreferencesAsync {}

class _MockLogBox extends Mock implements LogBox {}

/// Records each question and answers when the test calls [answer] or [fail].
class _FakeAuthentication extends Fake implements LocalAuthentication {
  final questions = <String>[];
  final _open = <Completer<bool>>[];
  FutureOr<bool> Function() isSupported = () => true;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    expect(sensitiveTransaction, false);
    expect(persistAcrossBackgrounding, false);
    expect(biometricOnly, false);
    questions.add(localizedReason);
    final answer = Completer<bool>();
    _open.add(answer);
    return answer.future;
  }

  @override
  Future<bool> isDeviceSupported() async => isSupported();

  /// Calls of [stopAuthentication].
  int stops = 0;

  @override
  Future<bool> stopAuthentication() async {
    stops++;
    return true;
  }

  Future<void> answer(bool value) async {
    _open.removeLast().complete(value);
    await pumpEventQueue();
  }

  Future<void> fail(Object error) async {
    _open.removeLast().completeError(error);
    await pumpEventQueue();
  }

  Future<void> failWith(LocalAuthExceptionCode code) =>
      fail(LocalAuthException(code: code));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const enable = 'Turn on the app lock';
  const unlock = 'Unlock Mangastash';

  late _MockStorage storage;
  late MemoryStorage logs;
  late _FakeAuthentication authentication;
  late DateTime now;

  /// What the app told the phone about its picture in the app switcher.
  late List<Object?> hidden;

  const preview = MethodChannel('com.robzimpulse.mangastash/preview');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Like the engine: `paused` from `resumed` gives inactive, hidden, paused,
  /// and `resumed` from `paused` gives hidden, inactive, resumed.
  Future<void> send(AppLifecycleState state) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          SystemChannels.lifecycle.name,
          const StringCodec().encodeMessage(state.toString()),
          (_) {},
        );
    await pumpEventQueue();
  }

  /// With [isShown] false, the lock page is not there yet.
  Future<AppLockManager> create({bool? isEnabled, bool isShown = true}) async {
    when(() => storage.getBool('app_lock_enabled'))
        .thenAnswer((_) async => isEnabled);
    final log = _MockLogBox();
    when(() => log.storage).thenReturn(Storage(liveDataStorage: logs));
    final manager = await AppLockManager.create(
      storage: storage,
      authentication: authentication,
      log: log,
      clock: () => now,
    );
    addTearDown(manager.dispose);
    if (isShown) manager.start();
    await pumpEventQueue();
    return manager;
  }

  /// The lock is on, and the first question is answered.
  Future<AppLockManager> createUnlocked() async {
    final manager = await create(isEnabled: true);
    await authentication.answer(true);
    expect(manager.appLockStream.value, const AppLock(isEnabled: true));
    authentication.questions.clear();
    return manager;
  }

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    storage = _MockStorage();
    when(() => storage.setBool(any(), any())).thenAnswer((_) async {});
    logs = MemoryStorage();
    authentication = _FakeAuthentication();
    now = DateTime.utc(2026, 12, 25);
    hidden = [];
    messenger.setMockMethodCallHandler(preview, (call) async {
      expect(call.method, 'setHidden');
      hidden.add(call.arguments);
      return null;
    });
    await send(AppLifecycleState.resumed);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(preview, null);
    debugDefaultTargetPlatformOverride = null;
  });

  group('the setting', () {
    test('is off with an empty storage', () async {
      final manager = await create();

      expect(manager.appLockStream.value, const AppLock());
      expect(authentication.questions, isEmpty);
    });

    test('turns on and is stored after a success', () async {
      final manager = await create();

      final change = manager.updateAppLock(isEnabled: true);
      await pumpEventQueue();
      expect(manager.appLockStream.value, const AppLock());
      await authentication.answer(true);
      await change;

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, [enable]);
      verify(() => storage.setBool('app_lock_enabled', true)).called(1);
    });

    final refusals = <String, Future<void> Function()>{
      'a failed check': () => authentication.answer(false),
      'a cancel': () =>
          authentication.failWith(LocalAuthExceptionCode.userCanceled),
      'no passcode': () =>
          authentication.failWith(LocalAuthExceptionCode.noCredentialsSet),
    };
    for (final MapEntry(key: name, value: refuse) in refusals.entries) {
      test('stays off after $name', () async {
        final manager = await create();

        final change = manager.updateAppLock(isEnabled: true);
        await pumpEventQueue();
        await refuse();
        await change;

        expect(manager.appLockStream.value, const AppLock());
        verifyNever(() => storage.setBool(any(), any()));
      });
    }

    test('turns off without a question', () async {
      final manager = await createUnlocked();

      await manager.updateAppLock(isEnabled: false);

      expect(manager.appLockStream.value, const AppLock());
      expect(authentication.questions, isEmpty);
      verify(() => storage.setBool('app_lock_enabled', false)).called(1);
    });

    test('two quick changes ask once', () async {
      final manager = await create();

      final changes = [
        manager.updateAppLock(isEnabled: true),
        manager.updateAppLock(isEnabled: true),
      ];
      await pumpEventQueue();
      await authentication.answer(true);
      await Future.wait(changes);

      expect(authentication.questions, [enable]);
      expect(manager.appLockStream.value.isEnabled, true);
    });

    test('canLock says whether the device can check the user', () async {
      final manager = await create();

      expect(await manager.canLock(), true);
      authentication.isSupported = () => false;
      expect(await manager.canLock(), false);
      authentication.isSupported = () => throw PlatformException(code: 'x');
      expect(await manager.canLock(), false);
    });

    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      test('a stored lock does nothing on ${platform.name}', () async {
        debugDefaultTargetPlatformOverride = platform;
        final manager = await create(isEnabled: true);
        expect(manager.appLockStream.value, const AppLock());

        await send(AppLifecycleState.paused);
        await send(AppLifecycleState.resumed);

        expect(manager.appLockStream.value, const AppLock());
        expect(authentication.questions, isEmpty);
      });
    }
  });

  group('locking', () {
    test('the start is locked and asks', () async {
      final manager = await create(isEnabled: true);

      expect(
        manager.appLockStream.value,
        const AppLock(isEnabled: true, isLocked: true),
      );
      expect(authentication.questions, [unlock]);
    });

    test('a start behind another window asks when the app is active', () async {
      await send(AppLifecycleState.inactive);
      final manager = await create(isEnabled: true);
      expect(manager.appLockStream.value.isLocked, true);
      expect(authentication.questions, isEmpty);

      await send(AppLifecycleState.resumed);

      expect(authentication.questions, [unlock]);
    });

    test('nothing asks before the lock page is there (#366)', () async {
      final manager = await create(isEnabled: true, isShown: false);
      expect(manager.appLockStream.value.isLocked, true);
      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.resumed);
      expect(authentication.questions, isEmpty);

      manager.start();
      await pumpEventQueue();

      expect(authentication.questions, [unlock]);
    });

    test('a lock page that comes again does not ask again (#366)', () async {
      final manager = await create(isEnabled: true);
      await authentication.failWith(LocalAuthExceptionCode.userCanceled);

      manager.start();
      await pumpEventQueue();

      expect(authentication.questions, [unlock]);
    });

    test('the lock page without a lock asks nothing (#366)', () async {
      await create(isEnabled: false);

      expect(authentication.questions, isEmpty);
    });

    test('a window above the app does not lock', () async {
      final manager = await createUnlocked();

      await send(AppLifecycleState.inactive);
      expect(manager.appLockStream.value.isLocked, false);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value.isLocked, false);
      expect(authentication.questions, isEmpty);
    });

    test('leaving locks at once, and the return asks once', () async {
      final manager = await createUnlocked();

      await send(AppLifecycleState.hidden);
      expect(manager.appLockStream.value.isLocked, true);
      await send(AppLifecycleState.paused);
      expect(authentication.questions, isEmpty);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value.isLocked, true);
      expect(authentication.questions, [unlock]);
    });

    test('after turning it off, leaving does not lock', () async {
      final manager = await createUnlocked();
      await manager.updateAppLock(isEnabled: false);

      await send(AppLifecycleState.paused);

      expect(manager.appLockStream.value, const AppLock());
    });

    test('dispose ends it', () async {
      final manager = await createUnlocked();
      final values = <AppLock>[];
      manager.appLockStream.listen(values.add);
      await pumpEventQueue();
      values.clear();
      await manager.dispose();

      await send(AppLifecycleState.paused);

      expect(values, isEmpty);
    });

    test('an answer after dispose does nothing', () async {
      final manager = await create(isEnabled: true);
      await manager.dispose();

      await authentication.answer(true);
    });

    test('dispose closes an open question, and none follows (#366)', () async {
      final manager = await create(isEnabled: true);
      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.resumed);

      await manager.dispose();
      expect(authentication.stops, 1);
      await authentication.failWith(LocalAuthExceptionCode.systemCanceled);

      expect(authentication.questions, [unlock]);
    });

    test('dispose without a question closes nothing (#366)', () async {
      final manager = await createUnlocked();

      await manager.dispose();

      expect(authentication.stops, 0);
    });
  });

  group('an own window', () {
    late Completer<String> window;

    setUp(() => window = Completer());

    test('a return within 1 minute does not lock', () async {
      final manager = await createUnlocked();
      unawaited(manager.runOwnWindow(() => window.future));

      await send(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 60));
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, isEmpty);
    });

    test('a later return is locked before the first picture', () async {
      final manager = await createUnlocked();
      unawaited(manager.runOwnWindow(() => window.future));

      await send(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 61));
      await send(AppLifecycleState.inactive);
      expect(manager.appLockStream.value.isLocked, true);
      await send(AppLifecycleState.resumed);

      expect(authentication.questions, [unlock]);
    });

    for (final (seconds, isLocked) in [(10, false), (61, true)]) {
      test('Android: a window that ends before a return after '
          '$seconds seconds', () async {
        final manager = await createUnlocked();
        final result = manager.runOwnWindow(() => window.future);

        await send(AppLifecycleState.paused);
        now = now.add(Duration(seconds: seconds));
        window.complete('result');
        await pumpEventQueue();
        await send(AppLifecycleState.resumed);

        expect(manager.appLockStream.value.isLocked, isLocked);
        expect(await result, 'result');
      });
    }

    test('leaving after the window locks at once', () async {
      final manager = await createUnlocked();
      final result = manager.runOwnWindow(() => window.future);
      window.complete('result');
      await result;

      await send(AppLifecycleState.paused);

      expect(manager.appLockStream.value.isLocked, true);
    });

    test('a window that fails gives its error and covers nothing', () async {
      final manager = await createUnlocked();
      await expectLater(
        manager.runOwnWindow(() => throw StateError('no window')),
        throwsStateError,
      );

      await send(AppLifecycleState.paused);

      expect(manager.appLockStream.value.isLocked, true);
    });

    test('a window that never ends covers one leave only', () async {
      final manager = await createUnlocked();
      unawaited(manager.runOwnWindow(() => window.future));
      await send(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 10));
      await send(AppLifecycleState.resumed);
      expect(manager.appLockStream.value.isLocked, false);

      await send(AppLifecycleState.paused);

      expect(manager.appLockStream.value.isLocked, true);
    });

    test('a window from before the lock was on covers nothing', () async {
      final manager = await create();
      unawaited(manager.runOwnWindow(() => window.future));
      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.resumed);
      final change = manager.updateAppLock(isEnabled: true);
      await pumpEventQueue();
      await authentication.answer(true);
      await change;

      await send(AppLifecycleState.paused);

      expect(manager.appLockStream.value.isLocked, true);
    });

    test('a clock that goes back locks', () async {
      final manager = await createUnlocked();
      unawaited(manager.runOwnWindow(() => window.future));

      await send(AppLifecycleState.paused);
      now = now.subtract(const Duration(hours: 1));
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value.isLocked, true);
    });
  });

  group('the picture in the app switcher', () {
    for (final isEnabled in [true, false, null]) {
      test('a start with the stored value $isEnabled', () async {
        await create(isEnabled: isEnabled);

        expect(hidden, [isEnabled ?? false]);
      });
    }

    test('follows the switch', () async {
      final manager = await create();
      final change = manager.updateAppLock(isEnabled: true);
      await pumpEventQueue();
      await authentication.answer(true);
      await change;
      expect(hidden, [false, true]);

      await manager.updateAppLock(isEnabled: false);
      expect(hidden, [false, true, false]);
    });

    test('nothing is sent where the lock does not work', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await create(isEnabled: true);

      expect(hidden, isEmpty);
    });

    test('an error is logged, and the lock still works', () async {
      messenger.setMockMethodCallHandler(
        preview,
        (_) => throw PlatformException(code: 'no window'),
      );
      final manager = await create(isEnabled: true);

      expect(logs.data, hasLength(1));
      expect(manager.appLockStream.value.isLocked, true);
      expect(authentication.questions, [unlock]);
    });
  });

  group('covering', () {
    test('iPhone: covered while the app is not active', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final manager = await createUnlocked();

      await send(AppLifecycleState.inactive);
      expect(
        manager.appLockStream.value,
        const AppLock(isEnabled: true, isCovered: true),
      );
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, isEmpty);
    });

    test('iPhone: never covered with the lock off', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final manager = await create();

      await send(AppLifecycleState.inactive);

      expect(manager.appLockStream.value, const AppLock());
    });

    test('Android: never covered, for split screen', () async {
      final manager = await createUnlocked();

      await send(AppLifecycleState.inactive);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
    });
  });

  group('the question', () {
    test('Android 7: the passcode page is a leave, but asks once', () async {
      final manager = await create(isEnabled: true);

      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.inactive);
      await authentication.answer(true);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, [unlock]);
    });

    test('an answer while the app is still away unlocks too', () async {
      final manager = await create(isEnabled: true);

      await send(AppLifecycleState.paused);
      await authentication.answer(true);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, [unlock]);
    });

    test('a cancel on the passcode page does not ask again', () async {
      final manager = await create(isEnabled: true);

      // Android 7 gives the answer of its passcode page on the way back.
      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.inactive);
      await authentication.failWith(LocalAuthExceptionCode.userCanceled);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value.isLocked, true);
      expect(authentication.questions, [unlock]);
    });

    // Android calls it a cancel of the user when the display goes off.
    for (final code in [
      LocalAuthExceptionCode.systemCanceled,
      LocalAuthExceptionCode.userCanceled,
    ]) {
      test('leaving during the question asks again after the return, '
          '${code.name}', () async {
        final manager = await create(isEnabled: true);

        await send(AppLifecycleState.paused);
        await authentication.failWith(code);
        expect(authentication.questions, [unlock]);
        await send(AppLifecycleState.resumed);

        expect(manager.appLockStream.value.isLocked, true);
        expect(authentication.questions, [unlock, unlock]);
      });
    }

    test('the same when the answer arrives after the return', () async {
      await create(isEnabled: true);

      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.resumed);
      expect(authentication.questions, [unlock]);
      await authentication.failWith(LocalAuthExceptionCode.systemCanceled);

      expect(authentication.questions, [unlock, unlock]);
    });

    test('a cancel is final until the next return', () async {
      final manager = await create(isEnabled: true);
      await authentication.failWith(LocalAuthExceptionCode.userCanceled);

      await send(AppLifecycleState.inactive);
      await send(AppLifecycleState.resumed);
      expect(authentication.questions, [unlock]);

      await send(AppLifecycleState.paused);
      await send(AppLifecycleState.resumed);
      expect(authentication.questions, [unlock, unlock]);
      expect(manager.appLockStream.value.isLocked, true);
    });

    test('two quick taps on Unlock ask once', () async {
      final manager = await create(isEnabled: true);
      await authentication.failWith(LocalAuthExceptionCode.userCanceled);
      authentication.questions.clear();

      unawaited(manager.unlockApp());
      unawaited(manager.unlockApp());
      await pumpEventQueue();

      expect(authentication.questions, [unlock]);
    });

    test('turning it on through the passcode page does not lock', () async {
      final manager = await create();

      unawaited(manager.updateAppLock(isEnabled: true));
      await pumpEventQueue();
      await send(AppLifecycleState.paused);
      await authentication.answer(true);
      await send(AppLifecycleState.resumed);

      expect(manager.appLockStream.value, const AppLock(isEnabled: true));
      expect(authentication.questions, [enable]);
    });
  });

  group('the answer', () {
    test(
      'no passcode on the device opens the app and keeps the lock on',
      () async {
        final manager = await create(isEnabled: true);

        await authentication.failWith(LocalAuthExceptionCode.noCredentialsSet);

        expect(manager.appLockStream.value, const AppLock(isEnabled: true));
        verifyNever(() => storage.setBool(any(), any()));
      },
    );

    final failures = <String, (Future<void> Function(), AppLockFailure?)>{
      'false': (() => authentication.answer(false), AppLockFailure.other),
      'a platform error': (
        () => authentication.fail(PlatformException(code: 'x')),
        AppLockFailure.other,
      ),
      for (final code in LocalAuthExceptionCode.values)
        if (code != LocalAuthExceptionCode.noCredentialsSet)
          code.name: (
            () => authentication.failWith(code),
            switch (code) {
              LocalAuthExceptionCode.temporaryLockout ||
              LocalAuthExceptionCode.biometricLockout =>
                AppLockFailure.tooManyTries,
              LocalAuthExceptionCode.userCanceled ||
              LocalAuthExceptionCode.systemCanceled => null,
              _ => AppLockFailure.other,
            },
          ),
    };
    for (final MapEntry(key: name, value: (fail, failure))
        in failures.entries) {
      test('$name keeps the app locked', () async {
        final manager = await create(isEnabled: true);

        await fail();

        expect(
          manager.appLockStream.value,
          AppLock(isEnabled: true, isLocked: true, failure: failure),
        );
        expect(authentication.questions, [unlock]);
      });
    }

    test('a new question clears the failure', () async {
      final manager = await create(isEnabled: true);
      await authentication.answer(false);

      unawaited(manager.unlockApp());
      await pumpEventQueue();

      expect(manager.appLockStream.value.failure, null);
    });

    test('a failure is logged without an error, so no crash report', () async {
      await create(isEnabled: true);

      await authentication.failWith(LocalAuthExceptionCode.deviceError);

      final entry = logs.data.whereType<LogEntryModel>().single;
      expect(entry.extra?['code'], 'deviceError');
      expect(entry.error, null);
    });
  });
}
