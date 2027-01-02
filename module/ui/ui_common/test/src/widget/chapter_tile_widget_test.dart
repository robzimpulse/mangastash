// ChapterTileWidget: its two dates follow the DateDisplayScope above (#120), and
// its title names a chapter without a number (#205). A long group name and large
// dates fit into the row (#370). The cover has its own tap (#373).
//
// Run with: fvm flutter test test/src/widget/chapter_tile_widget_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/rendering.dart';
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

  for (final textScale in [1.0, 3.12]) {
    testWidgets('a long group and the dates fit, text size $textScale (#370)', (
      tester,
    ) async {
      final group = List.filled(20, 'Scans').join(' ');
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: ChapterTileWidget(
                  groups: group,
                  uploadedAt: uploadedAt,
                  lastReadAt: lastReadAt,
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      // A date is never cut: it takes a second line.
      for (final date in [uploadedAt, lastReadAt]) {
        final text = tester.renderObject<RenderParagraph>(
          find
              .descendant(
                of: find.text(date.readableFormat),
                matching: find.byType(RichText),
              )
              .first,
        );
        expect(text.didExceedMaxLines, isFalse);
        expect(text.size.width, lessThanOrEqualTo(300));
      }
    });
  }

  group('the cover (#373)', () {
    late List<String> calls;

    Future<void> pumpTile(
      WidgetTester tester, {
      bool withCoverTap = true,
      String? coverUrl,
    }) {
      calls = [];
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChapterTileWidget.chapter(
              manga: Manga(title: 'Solo', coverUrl: coverUrl),
              chapter: const Chapter(chapter: '1'),
              cacheManager: _FailingCacheManager(),
              onTap: () => calls.add('chapter'),
              onTapLongPress: () => calls.add('menu'),
              onTapCover: withCoverTap ? () => calls.add('title') : null,
            ),
          ),
        ),
      );
    }

    for (final coverUrl in [null, 'https://host/cover.jpg']) {
      testWidgets('opens the title, the rest the chapter ($coverUrl)', (
        tester,
      ) async {
        await pumpTile(tester, coverUrl: coverUrl);
        final cover = find.bySemanticsLabel('Open Solo');
        expect(tester.getSize(cover).width, 84);

        await tester.tap(cover);
        await tester.tap(find.text('Chapter 1'));
        await tester.longPress(cover);

        expect(calls, ['title', 'chapter', 'menu']);
      });
    }

    testWidgets('has no place without a cover and a tap', (tester) async {
      await pumpTile(tester, withCoverTap: false);

      expect(find.bySemanticsLabel('Open Solo'), findsNothing);
      expect(tester.getTopLeft(find.text('Solo')).dx, 0);
    });
  });
}

/// Loads no image: the cover stays in its loading state.
class _FailingCacheManager extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    return const Stream.empty();
  }
}
