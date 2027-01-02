// Widget tests for StoredChaptersBannerWidget (issue #385): it names the
// source, offers Retry, and fits large text on a small phone.
//
// Usage: run with
// `fvm flutter test test/src/widget/stored_chapters_banner_widget_test.dart`
// from module/ui/ui_common.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/src/widget/stored_chapters_banner_widget.dart';

void main() {
  for (final textScale in [1.0, 3.12]) {
    testWidgets('says what the list is and asks again: x$textScale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var retries = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StoredChaptersBannerWidget(
                sourceName: 'Manga Dex',
                onRetry: () => retries++,
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'Could not reach Manga Dex. These are your saved chapters; '
          'new ones can be missing.',
        ),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      expect(retries, 1);
    });
  }
}
