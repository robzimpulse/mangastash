// AboutScreen: version, project links and the license page (#302).
//
// Run with: fvm flutter test test/src/about_screen/about_screen_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:core_environment/core_environment.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/about_screen/about_screen.dart';

/// The smallest PNG: one transparent pixel.
final _icon = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void main() {
  late List<Uri> opened;

  setUp(() {
    opened = [];
    PackageInfo.setMockInitialValues(
      appName: 'mangastash',
      packageName: 'com.robzimpulse.mangastash',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
  });

  /// `pumpAndSettle` never returns: ScaffoldScreen has an endless shimmer.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<bool> Function(Uri uri)? onOpenLink,
    double textScale = 1,
    Size size = const Size(400, 900),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AboutScreen(
          icon: MemoryImage(_icon),
          onOpenLink:
              onOpenLink ??
              (uri) async {
                opened.add(uri);
                return true;
              },
        ),
      ),
    );
    await pumpFrames(tester);
  }

  testWidgets('shows icon, name and version', (tester) async {
    await pumpScreen(tester);

    expect(find.text('About'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Manga Stash'), findsOneWidget);
    expect(find.text('1.2.3 (45)'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
  });

  testWidgets('shows no empty brackets without a build number', (tester) async {
    // The web build has no build number.
    PackageInfo.setMockInitialValues(
      appName: 'mangastash',
      packageName: 'com.robzimpulse.mangastash',
      version: '1.2.3',
      buildNumber: '',
      buildSignature: '',
    );
    await pumpScreen(tester);

    expect(find.text('1.2.3'), findsOneWidget);
  });

  const links = {
    'Source code': 'https://github.com/robzimpulse/mangastash',
    'Releases': 'https://github.com/robzimpulse/mangastash/releases',
    'Report a problem': 'https://github.com/robzimpulse/mangastash/issues/new',
  };

  for (final MapEntry(key: title, value: address) in links.entries) {
    testWidgets('$title opens its address', (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text(title));
      await pumpFrames(tester);

      expect(opened, [Uri.parse(address)]);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  for (final (name, onOpenLink) in <(String, Future<bool> Function(Uri))>[
    ('returns false', (_) async => false),
    ('throws', (_) async => throw Exception('no browser')),
  ]) {
    testWidgets('shows the address when opening $name', (tester) async {
      await pumpScreen(tester, onOpenLink: onOpenLink);

      await tester.tap(find.text('Releases'));
      await pumpFrames(tester);

      expect(find.text('Could not open ${links['Releases']}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('closing the page while a link opens is safe', (tester) async {
    final result = Completer<bool>();
    await pumpScreen(tester, onOpenLink: (_) => result.future);

    await tester.tap(find.text('Releases'));
    await tester.pumpWidget(const SizedBox());
    result.complete(false);
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the license page with name and version', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Open-source licenses'));
    await pumpFrames(tester);

    final page = tester.widget<LicensePage>(find.byType(LicensePage));
    expect(page.applicationName, 'Manga Stash');
    expect(page.applicationVersion, '1.2.3 (45)');
    expect(page.applicationIcon, isNotNull);
  });

  for (final width in [320.0, 393.0]) {
    testWidgets('largest text shows every word, $width wide', (tester) async {
      await pumpScreen(tester, textScale: 3.12, size: Size(width, 3000));

      expect(tester.takeException(), isNull);
      // A text that gets less height than it needs is cut without an error.
      for (final value in [
        'Manga Stash',
        '1.2.3 (45)',
        'GitHub',
        'Open-source licenses',
        ...links.keys,
      ]) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(value), matching: find.byType(RichText)),
        );
        expect(
          text.size.height,
          greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
          reason: value,
        );
      }
    });
  }
}
