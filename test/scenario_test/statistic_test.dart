// The Statistic page in the whole app: menu entry -> page -> database (#298).
//
// Run with: fvm flutter test test/scenario_test/statistic_test.dart
import 'package:core_storage/core_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

import '../extension/patrol_tester_extension.dart';

void main() {
  testScreen(
    'More leads to the numbers of the saved data',
    // Not in onRunTest: a query of the open app would block it there.
    onSetupTest: (locator) async {
      await locator<MangaDao>().adds(
        values: {
          const MangaTablesCompanion(
            id: Value('manga'),
            title: Value('manga'),
            webUrl: Value('manga_url'),
            source: Value('Manga Dex'),
          ): [],
        },
      );
      await locator<LibraryDao>().add('manga');
      await locator<ChapterDao>().adds(
        values: {
          for (final number in ['1', '2'])
            ChapterTablesCompanion(
              id: Value('chapter_$number'),
              mangaId: const Value('manga'),
              chapter: Value(number),
              webUrl: Value('chapter_url_$number'),
              lastReadAt: Value(number == '1' ? DateTime.now() : null),
            ): [],
        },
      );
    },
    onRunTest: (locator, $) async {
      Future<void> pumpFrames() async {
        for (var i = 0; i < 5; i++) {
          await $.pump(const Duration(milliseconds: 200));
        }
      }

      Finder row(String title, String value) {
        return find.descendant(
          of: find.widgetWithText(ListTile, title),
          matching: find.text(value),
        );
      }

      await $.tester.tap(find.text('More'));
      await pumpFrames();
      await $.tester.tap(find.text('Statistic'));
      await pumpFrames();

      expect(row('Last 7 days', '1'), findsOneWidget);
      expect(row('Current streak', '1 day'), findsOneWidget);
      await $.tester.scrollUntilVisible(
        find.text('Chapters left'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(row('Chapters left', '1'), findsOneWidget);
    },
  );
}
