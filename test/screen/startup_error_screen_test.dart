// The startup error screen is shown before any router or MaterialApp exists,
// so it has to bring its own, and Retry has to run startup again (#257).
//
// Run with: fvm flutter test test/screen/startup_error_screen_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/screen/splash_screen.dart';
import 'package:mangastash/screen/startup_error_screen.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

/// The splash screen animates forever, so `pumpAndSettle` never returns.
Future<void> pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('startup error shows without a router and Retry starts again',
      (tester) async {
    ServiceLocatorInitiator.setServiceLocatorFactory(
      () => GetItServiceLocator(),
    );
    final locator = ServiceLocator.asNewInstance();
    var attempts = 0;

    // No MaterialApp around it, as in `main.dart`.
    await tester.pumpWidget(
      WrapperScreen(
        locatorBuilder: () => Future(() {
          attempts++;
          if (attempts < 3) throw Exception('boom $attempts');
          return locator;
        }),
        appScreenBuilder: (_, __) => const Text(
          'APP',
          textDirection: TextDirection.ltr,
        ),
        splashScreenBuilder: (_) => const SplashScreen(),
        errorScreenBuilder: (context, error) => StartupErrorScreen(
          text: error.toString(),
          onTapRetry: () => WrapperScreen.restart(context),
        ),
      ),
    );
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('boom 1'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await pumpFrames(tester);

    expect(find.textContaining('boom 2'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('APP'), findsOneWidget);
  });
}
