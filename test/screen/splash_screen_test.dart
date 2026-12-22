// The in-app splash must continue the native splash: same navy, same mark,
// no white flash between them.
//
// Run with: fvm flutter test test/screen/splash_screen_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('mark sits where the native splash draws it', (tester) async {
    await tester.pumpWidget(const SplashScreen());

    final mark = find.byType(Image);
    final indicator = find.byType(CircularProgressIndicator);
    final centre = tester.getCenter(find.byType(Scaffold));
    expect(tester.getCenter(mark), centre);
    // 132 is the size render.sh gives the mark in every native splash.
    expect(tester.getSize(mark), const Size.square(132));
    expect(tester.getCenter(indicator).dx, centre.dx);
    expect(
      tester.getTopLeft(indicator).dy,
      tester.getBottomLeft(mark).dy + 32,
    );
  });

  testWidgets('status bar icons are light on the navy canvas', (tester) async {
    await tester.pumpWidget(const SplashScreen());

    expect(
      SystemChrome.latestStyle?.statusBarIconBrightness,
      Brightness.light,
    );
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
  });
}
