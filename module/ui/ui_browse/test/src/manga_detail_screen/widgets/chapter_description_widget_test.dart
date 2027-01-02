// ChapterDescriptionWidget: a genre button grows with the text size, and is easy
// to tap (#371).
//
// Run with: fvm flutter test test/src/manga_detail_screen/widgets/chapter_description_widget_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_browse/src/manga_detail_screen/widgets/chapter_description_widget.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  for (final textScale in [1.0, 2.0, 3.12]) {
    testWidgets('a genre is not cut at text size $textScale', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: const Scaffold(
              body: ChapterDescriptionWidget(
                isLoading: false,
                tags: [Tag(id: 'a', name: 'Action')],
              ),
            ),
          ),
        ),
      );

      final text = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Action'),
          matching: find.byType(RichText),
        ),
      );
      expect(
        text.size.height,
        text.getMaxIntrinsicHeight(text.size.width),
      );
      expect(
        tester.getSize(find.byType(OutlinedButton)).height,
        greaterThanOrEqualTo(48),
      );
    });
  }

  testWidgets('two rows of genres do not touch at a large text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3.12)),
          child: Scaffold(
            body: ChapterDescriptionWidget(
              isLoading: false,
              tags: [
                for (final e in ['Action', 'Adventure', 'Supernatural'])
                  Tag(id: e, name: e),
              ],
            ),
          ),
        ),
      ),
    );

    final buttons = find.byType(OutlinedButton);
    expect(
      tester.getTopLeft(buttons.last).dy -
          tester.getBottomLeft(buttons.first).dy,
      greaterThanOrEqualTo(4),
    );
  });
}
