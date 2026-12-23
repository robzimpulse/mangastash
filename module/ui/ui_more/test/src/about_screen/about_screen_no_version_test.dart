// AboutScreen while the app version is not known (#302).
//
// A file of its own: PackageInfo keeps the first version it gets, so the mock
// values of about_screen_test.dart would hide this state.
//
// Run with: fvm flutter test test/src/about_screen/about_screen_no_version_test.dart
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/about_screen/about_screen.dart';

/// The smallest PNG: one transparent pixel.
final _icon = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('leaves the version empty when it cannot be read', (
    tester,
  ) async {
    var isAsked = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (_) async {
        isAsked = true;
        throw PlatformException(code: 'unavailable');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AboutScreen(
          icon: MemoryImage(_icon),
          onOpenLink: (_) async => true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(isAsked, isTrue);
    expect(find.text('Manga Stash'), findsOneWidget);
    expect(find.text(''), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);

    await tester.tap(find.text('Open-source licenses'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final page = tester.widget<LicensePage>(find.byType(LicensePage));
    expect(page.applicationVersion, '');
  });
}
