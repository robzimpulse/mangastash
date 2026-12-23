// StatisticScreen: the numbers, the bars and the empty states (#298).
//
// Run with:
// fvm flutter test test/src/statistic_screen/statistic_screen_test.dart
import 'dart:async';

import 'package:core_environment/core_environment.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/statistic_screen/statistic_screen.dart';
import 'package:ui_more/src/statistic_screen/statistic_screen_cubit.dart';
import 'package:ui_more/src/statistic_screen/widget/reads_per_day_chart.dart';

class _FakeListenStatisticUseCase implements ListenStatisticUseCase {
  final controller = StreamController<Statistic>();

  @override
  Stream<Statistic> get statisticStream => controller.stream;
}

Statistic _statistic({
  int chaptersRead = 128,
  List<int>? readsPerDay,
  int streak = 3,
  int titles = 24,
  List<StatisticCount> tags = const [StatisticCount('Action', 13)],
}) {
  return Statistic(
    today: DateTime(2026, 12, 23),
    chaptersRead: chaptersRead,
    readsPerDay: readsPerDay ?? [9, ...List.filled(22, 1), 2, 2, 2, 2, 2, 2, 0],
    streak: streak,
    titles: titles,
    libraryChaptersRead: 90,
    chaptersLeft: 310,
    sources: const [
      StatisticCount('Manga Dex', 14),
      StatisticCount('Asura Scans', 10),
    ],
    statuses: const [
      StatisticCount('Ongoing', 17),
      StatisticCount('Unknown', 7),
    ],
    tags: tags,
  );
}

void main() {
  late _FakeListenStatisticUseCase useCase;

  setUp(() => useCase = _FakeListenStatisticUseCase());
  tearDown(() => useCase.controller.close());

  /// `pumpAndSettle` never returns: ScaffoldScreen has an endless shimmer.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    Statistic? statistic,
    double textScale = 1,
    Size size = const Size(400, 2400),
    DateDisplay dateDisplay = const DateDisplay(),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    if (statistic != null) useCase.controller.add(statistic);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: DateDisplayScope(display: dateDisplay, child: child!),
        ),
        home: BlocProvider(
          create: (_) => StatisticScreenCubit(listenStatisticUseCase: useCase),
          child: const StatisticScreen(),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  void expectRow(String title, String value) {
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.text(value),
      ),
      findsOneWidget,
      reason: '$title: $value',
    );
  }

  testWidgets('waits for the first numbers', (tester) async {
    await pumpScreen(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Reading'), findsNothing);
  });

  testWidgets('shows every number', (tester) async {
    await pumpScreen(tester, statistic: _statistic());

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expectRow('Last 7 days', '12');
    expectRow('Last 30 days', '43');
    expectRow('Current streak', '3 days');
    expectRow('Titles', '24');
    expectRow('Chapters left', '310');
    expect(find.text('Of the chapters loaded in the app'), findsOneWidget);
    // "Chapters read" is a row of both parts.
    expect(find.text('Chapters read'), findsNWidgets(2));
    expect(find.text('128'), findsOneWidget);
    expect(find.text('90'), findsOneWidget);
    for (final title in [
      'Reading',
      'Library',
      'By source',
      'By status',
      'Top tags',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expectRow('Manga Dex', '14');
    expectRow('Asura Scans', '10');
    expectRow('Ongoing', '17');
    expectRow('Unknown', '7');
    expectRow('Action', '13');
  });

  testWidgets('a streak of one is one day', (tester) async {
    await pumpScreen(tester, statistic: _statistic(streak: 1));

    expectRow('Current streak', '1 day');
  });

  testWidgets('new numbers replace the old ones', (tester) async {
    await pumpScreen(tester, statistic: _statistic());

    useCase.controller.add(_statistic(chaptersRead: 129));
    await pumpFrames(tester);

    expect(find.text('129'), findsOneWidget);
    expect(find.text('128'), findsNothing);
  });

  testWidgets('nothing read yet: zeros and no bars', (tester) async {
    await pumpScreen(
      tester,
      statistic: _statistic(
        chaptersRead: 0,
        readsPerDay: List.filled(30, 0),
        streak: 0,
      ),
    );

    expect(find.text('No chapters read yet'), findsOneWidget);
    expect(find.byType(ReadsPerDayChart), findsNothing);
    expectRow('Last 30 days', '0');
    expectRow('Current streak', '0 days');
  });

  testWidgets('nothing read in 30 days: empty bars', (tester) async {
    await pumpScreen(
      tester,
      statistic: _statistic(readsPerDay: List.filled(30, 0), streak: 0),
    );

    expect(find.byType(ReadsPerDayChart), findsOneWidget);
    expect(find.text('most: 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty library: one line instead of the rows', (tester) async {
    await pumpScreen(tester, statistic: _statistic(titles: 0));

    expect(find.text('No titles in the library'), findsOneWidget);
    for (final text in ['Titles', 'By source', 'By status', 'Top tags']) {
      expect(find.text(text), findsNothing);
    }
    expect(find.text('Chapters read'), findsOneWidget);
  });

  testWidgets('no tags: no title for them', (tester) async {
    await pumpScreen(tester, statistic: _statistic(tags: const []));

    expect(find.text('By status'), findsOneWidget);
    expect(find.text('Top tags'), findsNothing);
  });

  testWidgets('an error shows a message until numbers arrive', (tester) async {
    await pumpScreen(tester);

    useCase.controller.addError(Exception('database'));
    await pumpFrames(tester);
    expect(find.text('Could not load the statistics'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    useCase.controller.add(_statistic());
    await pumpFrames(tester);
    expect(find.text('Could not load the statistics'), findsNothing);
    expect(find.text('128'), findsOneWidget);
  });

  group('bars', () {
    testWidgets('one bar per day, as high as its share of the busiest day', (
      tester,
    ) async {
      await pumpScreen(tester, statistic: _statistic());

      final bars = find.byKey(const ValueKey('reads_per_day_bar'));
      expect(bars, findsNWidgets(30));
      final heights = [
        for (final bar in bars.evaluate()) bar.size!.height,
      ];
      expect(heights[1], moreOrLessEquals(heights[0] / 9));
      expect(heights[23], moreOrLessEquals(heights[0] * 2 / 9));
      expect(heights.last, 1);
    });

    testWidgets('one chapter stays visible next to a very busy day', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        statistic: _statistic(readsPerDay: [200, 1, ...List.filled(28, 0)]),
      );

      final bars = find.byKey(const ValueKey('reads_per_day_bar'));
      final heights = [
        for (final bar in bars.evaluate()) bar.size!.height,
      ];
      expect(heights[1], greaterThan(heights[2]));
    });

    testWidgets('the first day follows the date format', (tester) async {
      await pumpScreen(tester, statistic: _statistic());
      expect(find.text('24 Nov 2026'), findsOneWidget);
      expect(find.text('most: 9'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
    });

    testWidgets('the first day follows another date format', (tester) async {
      await pumpScreen(
        tester,
        statistic: _statistic(),
        dateDisplay: const DateDisplay(format: DateDisplayFormat.yearMonthDay),
      );
      expect(find.text('2026-11-24'), findsOneWidget);
    });

    testWidgets('screen readers get one sentence', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpScreen(tester, statistic: _statistic());

      expect(
        find.bySemanticsLabel(
          'Chapters read per day in the last 30 days, most in one day: 9',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('most: 9'), findsNothing);
      semantics.dispose();
    });
  });

  for (final width in [320.0, 393.0]) {
    testWidgets('largest text shows every value, $width wide', (tester) async {
      await pumpScreen(
        tester,
        statistic: _statistic(chaptersRead: 12345, streak: 123),
        textScale: 3.12,
        size: Size(width, 6000),
      );

      expect(tester.takeException(), isNull);
      // A text that gets less height than it needs is cut without an error.
      for (final value in ['12345', '123 days', '310', '14', '13']) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(value), matching: find.byType(RichText)),
        );
        expect(
          text.size.height,
          greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
          reason: value,
        );
      }
      // The value does not take width from the title: words stay whole.
      final title = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Current streak'),
          matching: find.byType(RichText),
        ),
      );
      expect(title.constraints.maxWidth, greaterThan(width * 0.85));
    });
  }
}
