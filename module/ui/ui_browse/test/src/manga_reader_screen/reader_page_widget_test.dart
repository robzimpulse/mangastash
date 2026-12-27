// Widget tests for ReaderPageWidget: a page that failed to load can be loaded
// again alone (#331).
//
// The pages are inside a real MangaPageView, because it builds each page once
// and keeps it: a new state of the screen cannot refresh a failed page.
import 'dart:async';

import 'package:core_storage/core_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_page_view/manga_page_view.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui_browse/src/manga_reader_screen/widgets/reader_page_widget.dart';
import 'package:ui_common/ui_common.dart';

class _MockImagesCacheManager extends Mock implements ImagesCacheManager {}

void main() {
  late _MockImagesCacheManager cacheManager;

  /// What the pages asked the cache for, in order.
  late List<String> calls;

  setUp(() {
    calls = [];
    cacheManager = _MockImagesCacheManager();
    when(() => cacheManager.refresh(any())).thenAnswer((call) async {
      calls.add('refresh ${call.positionalArguments.first}');
    });
    // Every load fails. The image widget calls this method, and never
    // `getFileStream`, on an ImageCacheManager.
    when(
      () => cacheManager.getImageFile(
        any(),
        key: any(named: 'key'),
        headers: any(named: 'headers'),
        withProgress: any(named: 'withProgress'),
        maxHeight: any(named: 'maxHeight'),
        maxWidth: any(named: 'maxWidth'),
      ),
    ).thenAnswer((call) {
      calls.add('load ${call.positionalArguments.first}');
      return Stream.error(Exception('offline'));
    });
  });

  /// A loading circle never stops, so `pumpAndSettle` cannot be used.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Shows a chapter whose first three pages are loaded and failed.
  Future<void> pumpPages(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MangaPageView(
            mode: MangaPageViewMode.continuous,
            direction: MangaPageViewDirection.down,
            pageCount: 6,
            options: const MangaPageViewOptions(
              precacheAhead: 1,
              precacheBehind: 1,
            ),
            pageBuilder: (context, index) => ReaderPageWidget(
              url: 'https://h/$index.png',
              cacheManager: cacheManager,
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.text('Retry'), findsNWidgets(3));
  }

  testWidgets('Retry loads only the failed page again', (tester) async {
    await pumpPages(tester);
    calls.clear();

    await tester.tap(find.text('Retry').at(1));
    await pumpFrames(tester);

    expect(calls, ['refresh https://h/1.png', 'load https://h/1.png']);
  });

  testWidgets('Retry keeps the reading position', (tester) async {
    await pumpPages(tester);
    await tester.drag(find.byType(MangaPageView), const Offset(0, -60));
    await pumpFrames(tester);
    final page = find.byType(ReaderPageWidget).at(1);
    final top = tester.getTopLeft(page);

    await tester.tap(find.text('Retry').at(1));
    await tester.pump();
    expect(tester.getTopLeft(page), top);

    await pumpFrames(tester);
    expect(tester.getTopLeft(page), top);
  });

  testWidgets('Retry works again after a second failure', (tester) async {
    await pumpPages(tester);
    calls.clear();

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Retry').first);
      await pumpFrames(tester);
    }

    expect(calls.where((e) => e == 'load https://h/0.png'), hasLength(2));
  });

  testWidgets('Retry loads the page when the saved file cannot be replaced', (
    tester,
  ) async {
    await pumpPages(tester);
    when(() => cacheManager.refresh(any())).thenAnswer(
      (_) async => throw Exception('database is locked'),
    );
    calls.clear();

    await tester.tap(find.text('Retry').first);
    await pumpFrames(tester);

    expect(calls, ['load https://h/0.png']);
  });

  testWidgets('Retry shows the loading state while a new copy loads (#321)', (
    tester,
  ) async {
    await pumpPages(tester);
    final done = Completer<void>();
    when(() => cacheManager.refresh(any())).thenAnswer((_) => done.future);
    final errors = find.text('Retry').evaluate().length;

    await tester.tap(find.text('Retry').first);
    await pumpFrames(tester);
    expect(find.text('Retry'), findsNWidgets(errors - 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    done.complete();
    await pumpFrames(tester);
    expect(find.text('Retry'), findsNWidgets(errors));
  });
}
