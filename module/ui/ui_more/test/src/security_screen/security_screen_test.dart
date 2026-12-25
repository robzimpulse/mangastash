// SecurityScreen: the switch of the app lock and its texts (#301).
//
// Run with:
// fvm flutter test test/src/security_screen/security_screen_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/security_screen/security_screen.dart';
import 'package:ui_more/src/security_screen/security_screen_cubit.dart';

/// Records each change; the test publishes the result, like the answer of the
/// user does.
class _FakeAppLock implements ListenAppLockUseCase, UpdateAppLockUseCase {
  @override
  final BehaviorSubject<AppLock> appLockStream = BehaviorSubject.seeded(
    const AppLock(),
  );

  final changes = <bool>[];
  bool isLockable = true;

  @override
  Future<bool> canLock() async => isLockable;

  @override
  Future<void> updateAppLock({required bool isEnabled}) async =>
      changes.add(isEnabled);
}

void main() {
  const explanation =
      'Asks for fingerprint, face or phone passcode when you open Mangastash, '
      'and hides it in the app switcher.';
  const passcodeFirst = 'Set a passcode on this device first.';
  const limit =
      "The lock hides the app's screens. It does not encrypt the library or "
      'the backups.';

  late _FakeAppLock appLock;

  setUp(() => appLock = _FakeAppLock());

  /// `pumpAndSettle` never returns: ScaffoldScreen has an endless shimmer.
  Future<void> pumpFrames(WidgetTester tester, {int count = 5}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    double textScale = 1,
    int frames = 5,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: ResponsiveBreakpoints.builder(
            breakpoints: const [
              Breakpoint(start: 0, end: double.infinity, name: MOBILE),
            ],
            child: child!,
          ),
        ),
        home: BlocProvider(
          create: (_) => SecurityScreenCubit(
            listenAppLockUseCase: appLock,
            updateAppLockUseCase: appLock,
          ),
          child: const SecurityScreen(),
        ),
      ),
    );
    await pumpFrames(tester, count: frames);
  }

  final lockSwitch = find.widgetWithText(SwitchListTile, 'App lock');

  SwitchListTile tile(WidgetTester tester) => tester.widget(lockSwitch);

  testWidgets('the lock is off by default and explained', (tester) async {
    await pumpScreen(tester);

    expect(find.widgetWithText(AppBar, 'Security'), findsOneWidget);
    expect(find.text(explanation), findsOneWidget);
    expect(find.text(limit), findsOneWidget);
    expect(find.text(passcodeFirst), findsNothing);
    expect(tile(tester).value, isFalse);
    expect(tile(tester).onChanged, isNotNull);
  });

  testWidgets('the switch waits for the answer of the user', (tester) async {
    await pumpScreen(tester);

    await tester.tap(lockSwitch);
    await pumpFrames(tester);
    expect(appLock.changes, [true]);
    expect(tile(tester).value, isFalse);

    appLock.appLockStream.add(const AppLock(isEnabled: true));
    await pumpFrames(tester);
    expect(tile(tester).value, isTrue);
  });

  testWidgets('the first frame shows the stored setting', (tester) async {
    appLock.appLockStream.add(const AppLock(isEnabled: true));

    await pumpScreen(tester, frames: 0);

    expect(tile(tester).value, isTrue);
    await pumpFrames(tester);
  });

  testWidgets('without a passcode the switch is off and says why', (
    tester,
  ) async {
    appLock.isLockable = false;

    await pumpScreen(tester);

    expect(tile(tester).onChanged, isNull);
    expect(find.text(passcodeFirst), findsOneWidget);
    expect(find.text(explanation), findsNothing);
  });

  testWidgets('without a passcode a lock can still be turned off', (
    tester,
  ) async {
    appLock.isLockable = false;
    appLock.appLockStream.add(const AppLock(isEnabled: true));
    await pumpScreen(tester);

    await tester.tap(lockSwitch);

    expect(appLock.changes, [false]);
  });

  testWidgets('a passcode set in the meantime counts after the return', (
    tester,
  ) async {
    appLock.isLockable = false;
    await pumpScreen(tester);
    expect(tile(tester).onChanged, isNull);

    appLock.isLockable = true;
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await pumpFrames(tester);

    expect(tile(tester).onChanged, isNotNull);
    expect(find.text(explanation), findsOneWidget);
  });

  // 3.12 is the largest text size of iOS.
  for (final (textScale, width) in [(2.0, 360.0), (3.12, 560.0)]) {
    testWidgets('text of scale $textScale is not cut', (tester) async {
      // High, because the wide test font makes the rows very tall.
      tester.view.physicalSize = Size(width, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpScreen(tester, textScale: textScale);

      expect(tester.takeException(), isNull);
      for (final text in ['App lock', explanation, limit]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect(
          paragraph.size.height,
          paragraph.getMaxIntrinsicHeight(paragraph.size.width),
          reason: text,
        );
      }
    });
  }
}
