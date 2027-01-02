// AppLockGate: while the app is locked or covered, no page can be seen, used
// or read, and after it each page is as the user left it (#301).
//
// Run with: fvm flutter test test/screen/app_lock_gate_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/app_theme.dart';
import 'package:mangastash/screen/app_lock_gate.dart';
import 'package:rxdart/rxdart.dart';
import 'package:ui_common/ui_common.dart';

class _FakeAppLock implements ListenAppLockUseCase, UnlockAppUseCase {
  final subject = BehaviorSubject.seeded(const AppLock(isEnabled: true));
  int starts = 0;
  int unlocks = 0;

  @override
  ValueStream<AppLock> get appLockStream => subject.stream;

  @override
  void start() => starts++;

  @override
  Future<void> unlockApp() async => unlocks++;
}

void main() {
  const unlocked = AppLock(isEnabled: true);
  const locked = AppLock(isEnabled: true, isLocked: true);
  const covered = AppLock(isEnabled: true, isCovered: true);

  final title = find.text('Mangastash is locked');
  final unlock = find.text('Unlock');
  final icon = find.image(const AssetImage('assets/branding/splash_mark.png'));

  late _FakeAppLock appLock;
  late GoRouter router;
  late int presses;

  Future<void> pumpApp(
    WidgetTester tester, {
    AppLock value = unlocked,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    appLock.subject.add(value);
    await tester.pumpWidget(
      MaterialApp.router(
        darkTheme: appDarkTheme(),
        themeMode: themeMode,
        routerConfig: router,
        builder: (_, child) => AppLockGate(
          listenAppLockUseCase: appLock,
          unlockAppUseCase: appLock,
          child: child!,
        ),
      ),
    );
  }

  /// Shows the first picture after the change. A stream gives its event in a
  /// microtask, and `pump` alone looks for a new picture before it.
  Future<void> change(WidgetTester tester, AppLock value) async {
    appLock.subject.add(value);
    await tester.idle();
    await tester.pump();
  }

  Future<void> openSecondPage(WidgetTester tester) async {
    router.push('/second');
    await tester.pumpAndSettle();
    expect(find.text('Second page'), findsOneWidget);
  }

  setUp(() {
    appLock = _FakeAppLock();
    presses = 0;
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: Center(child: Text('First page'))),
        ),
        GoRoute(
          path: '/second',
          builder: (context, _) => Scaffold(
            appBar: AppBar(title: const Text('Second page')),
            body: Column(
              children: [
                const TextField(),
                FilledButton(
                  onPressed: () => presses++,
                  child: const Text('Press'),
                ),
                FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(title: Text('Dialog')),
                  ),
                  child: const Text('Open dialog'),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: 100,
                    itemBuilder: (_, index) =>
                        SizedBox(height: 50, child: Text('Row $index')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(appLock.subject.close);
  });

  testWidgets('a locked start shows only the lock page', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, value: locked);

    expect(title, findsOneWidget);
    expect(unlock, findsOneWidget);
    expect(find.text('First page'), findsNothing);
    expect(find.bySemanticsLabel('First page'), findsNothing);
    semantics.dispose();
  });

  testWidgets('it starts the questions once (#366)', (tester) async {
    await pumpApp(tester, value: locked);
    await pumpApp(tester, value: locked, themeMode: ThemeMode.dark);
    await change(tester, unlocked);
    await change(tester, locked);

    expect(appLock.starts, 1);
    expect(appLock.unlocks, 0);
  });

  testWidgets('without a lock the page is there', (tester) async {
    await pumpApp(tester);

    expect(find.text('First page'), findsOneWidget);
    expect(title, findsNothing);
    expect(icon, findsNothing);
  });

  testWidgets('the next picture after locking hides page and dialog', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester);
    await openSecondPage(tester);
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Dialog'), findsOneWidget);

    await change(tester, locked);

    expect(title, findsOneWidget);
    expect(find.text('Second page'), findsNothing);
    expect(find.text('Dialog'), findsNothing);
    expect(find.bySemanticsLabel('Dialog'), findsNothing);
    semantics.dispose();
  });

  for (final isBefore in [true, false]) {
    testWidgets('a message from ${isBefore ? 'before' : 'after'} the lock is '
        'not on the lock page', (tester) async {
      await pumpApp(tester);
      void show() => tester
          .element(find.text('First page', skipOffstage: false))
          .showSnackBar(message: 'Failed to add a title');

      if (isBefore) show();
      await tester.pump();
      await change(tester, locked);
      if (!isBefore) show();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(title, findsOneWidget);
      expect(find.text('Failed to add a title'), findsNothing);
    });
  }

  testWidgets('covered shows the icon alone and keeps the focus', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSecondPage(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus;

    await change(tester, covered);
    expect(icon, findsOneWidget);
    expect(title, findsNothing);
    expect(unlock, findsNothing);
    expect(find.text('Second page'), findsNothing);
    await change(tester, unlocked);

    expect(icon, findsNothing);
    expect(find.text('Second page'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, focus);
    expect(tester.testTextInput.isVisible, true);
  });

  testWidgets('a list keeps its position', (tester) async {
    await pumpApp(tester);
    await openSecondPage(tester);
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView, skipOffstage: false),
            matching: find.byType(Scrollable, skipOffstage: false),
          ),
        )
        .position;
    position().jumpTo(500);

    await change(tester, locked);
    await tester.pumpAndSettle();
    await change(tester, unlocked);

    expect(position().pixels, 500);
  });

  testWidgets('locking closes the keyboard', (tester) async {
    await pumpApp(tester);
    await openSecondPage(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, true);
    final focus = FocusManager.instance.primaryFocus;

    await change(tester, locked);
    await tester.pump();

    expect(tester.testTextInput.isVisible, false);
    expect(FocusManager.instance.primaryFocus, isNot(focus));
  });

  testWidgets('a tap does not reach the page', (tester) async {
    await pumpApp(tester);
    await openSecondPage(tester);
    final button = tester.getCenter(find.text('Press'));
    await tester.tapAt(button);
    expect(presses, 1);

    await change(tester, locked);
    await tester.tapAt(button);

    expect(presses, 1);
  });

  testWidgets('Back leaves the app while locked, not the page', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpApp(tester);
    await openSecondPage(tester);
    await change(tester, locked);
    calls.clear();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls.where((e) => e == 'SystemNavigator.pop'), hasLength(1));

    await change(tester, unlocked);
    expect(find.text('Second page'), findsOneWidget);

    calls.clear();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('First page'), findsOneWidget);
    expect(calls, isNot(contains('SystemNavigator.pop')));
  });

  testWidgets('Unlock asks', (tester) async {
    await pumpApp(tester, value: locked);

    await tester.tap(unlock);

    expect(appLock.unlocks, 1);
  });

  testWidgets('each failure has its message', (tester) async {
    final tooMany = find.text('Too many tries. Try again later.');
    final other = find.text('Could not unlock. Try again.');
    await pumpApp(tester, value: locked);
    expect(tooMany, findsNothing);
    expect(other, findsNothing);

    for (final (failure, shown, hidden) in [
      (AppLockFailure.tooManyTries, tooMany, other),
      (AppLockFailure.other, other, tooMany),
    ]) {
      await change(
        tester,
        AppLock(isEnabled: true, isLocked: true, failure: failure),
      );
      expect(shown, findsOneWidget);
      expect(hidden, findsNothing);
    }
  });

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets('the largest text fits on $size, icon in the centre', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 3.12;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(
        tester,
        value: const AppLock(
          isEnabled: true,
          isLocked: true,
          failure: AppLockFailure.tooManyTries,
        ),
      );

      expect(tester.takeException(), null);
      expect(tester.getSize(icon), const Size.square(132));
      expect(tester.getCenter(icon), size.center(Offset.zero));

      await tester.ensureVisible(unlock);
      await tester.pumpAndSettle();
      await tester.tap(unlock);
      expect(appLock.unlocks, 1);
      expect(tester.getCenter(title).dx, size.width / 2);
    });
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the texts can be read, app theme ${mode.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        value: const AppLock(
          isEnabled: true,
          isLocked: true,
          failure: AppLockFailure.other,
        ),
        themeMode: mode,
      );

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }

  testWidgets('it looks like the launch screen', (tester) async {
    await pumpApp(tester, value: locked);

    // Large text fills the width and would hide an icon that is off centre.
    final centre = tester.getCenter(find.byType(AppLockGate));
    expect(tester.getCenter(icon), centre);
    expect(tester.getCenter(title).dx, centre.dx);
    await change(tester, covered);
    expect(tester.getCenter(icon), centre);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      BrandColors.navy,
    );
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
  });
}
