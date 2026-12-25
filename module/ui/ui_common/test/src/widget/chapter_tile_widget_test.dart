// ChapterTileWidget: its two dates follow the DateDisplayScope above (#120), and
// its title names a chapter without a number (#205).
//
// Run with: fvm flutter test test/src/widget/chapter_tile_widget_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  final uploadedAt = DateTime(2024, 3, 5);
  final lastReadAt = DateTime(2024, 4, 6);
  // One instance, so only the scope can make it build again.
  final app = MaterialApp(
    home: Scaffold(
      body: ChapterTileWidget(uploadedAt: uploadedAt, lastReadAt: lastReadAt),
    ),
  );

  testWidgets('the title has no null and no text twice (#205)', (
    tester,
  ) async {
    const titles = [
      (Chapter(chapter: '12', title: 'The end'), 'Chapter 12 - The end'),
      (Chapter(chapter: '12'), 'Chapter 12'),
      (Chapter(title: 'Vol 1'), 'Vol 1'),
      (Chapter(), 'Oneshot'),
    ];

    for (final (chapter, title) in titles) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChapterTileWidget.chapter(chapter: chapter)),
        ),
      );
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('dates are relative without a scope', (tester) async {
    await tester.pumpWidget(app);

    // Both dates can have the same text, for example "2 years ago".
    expect(find.text(uploadedAt.readableFormat), findsAtLeastNWidgets(1));
    expect(find.text(lastReadAt.readableFormat), findsAtLeastNWidgets(1));
  });

  testWidgets('dates follow the scope, also when it changes', (tester) async {
    await tester.pumpWidget(
      DateDisplayScope(
        display: const DateDisplay(isRelative: false),
        child: app,
      ),
    );
    expect(find.text('5 Mar 2024'), findsOneWidget);
    expect(find.text('6 Apr 2024'), findsOneWidget);

    await tester.pumpWidget(
      DateDisplayScope(
        display: const DateDisplay(
          isRelative: false,
          format: DateDisplayFormat.yearMonthDay,
        ),
        child: app,
      ),
    );
    expect(find.text('2024-03-05'), findsOneWidget);
    expect(find.text('2024-04-06'), findsOneWidget);
  });
}
