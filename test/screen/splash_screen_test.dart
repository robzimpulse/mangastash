// The in-app splash must continue the native splash: same navy, same mark,
// no white flash between them.
//
// Run with: fvm flutter test test/screen/splash_screen_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/app_theme.dart';
import 'package:mangastash/screen/splash_screen.dart';

void main() {
  testWidgets('splash screen matches native splash', (tester) async {
    await tester.pumpWidget(const SplashScreen());

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, BrandColors.navy);
    expect(
      find.image(const AssetImage('assets/branding/splash_mark.png')),
      findsOneWidget,
    );
    final indicator = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(indicator.color, BrandColors.cyan);
  });
}
