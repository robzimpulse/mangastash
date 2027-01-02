// AppearanceScreen: the date settings are stored and shown (#120). The switch
// of the theme has one name (#372).
//
// Run with:
// fvm flutter test test/src/appearance_screen/appearance_screen_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/appearance_screen/appearance_screen.dart';
import 'package:ui_more/src/appearance_screen/appearance_screen_cubit.dart';

class _MockUpdateThemeUseCase extends Mock implements UpdateThemeUseCase {}

class _FakeListenThemeUseCase implements ListenThemeUseCase {
  _FakeListenThemeUseCase(ThemeData theme)
    : themeDataStream = BehaviorSubject.seeded(theme);

  @override
  final BehaviorSubject<ThemeData> themeDataStream;
}

class _FakeDateDisplay
    implements ListenDateDisplayUseCase, UpdateDateDisplayUseCase {
  @override
  final BehaviorSubject<DateDisplay> dateDisplayStream = BehaviorSubject.seeded(
    const DateDisplay(),
  );

  @override
  Future<void> updateDateDisplay({
    bool? isRelative,
    DateDisplayFormat? format,
  }) async {
    dateDisplayStream.add(
      dateDisplayStream.value.copyWith(isRelative: isRelative, format: format),
    );
  }
}

void main() {
  late _FakeDateDisplay dateDisplay;

  setUp(() => dateDisplay = _FakeDateDisplay());

  /// `pumpAndSettle` times out while something on the screen loads.
  Future<void> pumpFrames(WidgetTester tester, {int count = 5}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    double textScale = 1,
    int frames = 5,
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: ResponsiveBreakpoints.builder(
            breakpoints: const [
              Breakpoint(start: 0, end: double.infinity, name: MOBILE),
            ],
            child: child!,
          ),
        ),
        home: BlocProvider(
          create: (_) => AppearanceScreenCubit(
            updateThemeUseCase: _MockUpdateThemeUseCase(),
            listenThemeUseCase: _FakeListenThemeUseCase(
              theme ?? ThemeData.light(),
            ),
            updateDateDisplayUseCase: dateDisplay,
            listenDateDisplayUseCase: dateDisplay,
          ),
          child: const AppearanceScreen(),
        ),
      ),
    );
    await pumpFrames(tester, count: frames);
  }

  final relativeSwitch = find.widgetWithText(
    SwitchListTile,
    'Relative timestamps',
  );
  final formatList = find.byType(DropdownButton<DateDisplayFormat>);

  bool isListEnabled(WidgetTester tester) {
    return tester
            .widget<DropdownButton<DateDisplayFormat>>(formatList)
            .onChanged !=
        null;
  }

  testWidgets('relative is on and the format is off by default', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(tester.widget<SwitchListTile>(relativeSwitch).value, isTrue);
    expect(isListEnabled(tester), isFalse);
  });

  testWidgets('switching relative off stores it and enables the format', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(relativeSwitch);
    await pumpFrames(tester);

    expect(
      dateDisplay.dateDisplayStream.value,
      const DateDisplay(isRelative: false),
    );
    expect(tester.widget<SwitchListTile>(relativeSwitch).value, isFalse);
    expect(isListEnabled(tester), isTrue);
  });

  testWidgets('the list shows today in each format and stores the choice', (
    tester,
  ) async {
    dateDisplay.dateDisplayStream.add(const DateDisplay(isRelative: false));
    await pumpScreen(tester);
    final today = DateTime.now();

    await tester.tap(formatList);
    await pumpFrames(tester);
    for (final format in DateDisplayFormat.values) {
      expect(find.text(format.format(today)), findsAtLeastNWidgets(1));
    }

    await tester.tap(
      find.text(DateDisplayFormat.yearMonthDay.format(today)).last,
    );
    await pumpFrames(tester);

    expect(
      dateDisplay.dateDisplayStream.value,
      const DateDisplay(
        isRelative: false,
        format: DateDisplayFormat.yearMonthDay,
      ),
    );
    expect(
      tester.widget<DropdownButton<DateDisplayFormat>>(formatList).value,
      DateDisplayFormat.yearMonthDay,
    );
  });

  testWidgets('the first frame shows the stored setting', (tester) async {
    dateDisplay.dateDisplayStream.add(const DateDisplay(isRelative: false));

    await pumpScreen(tester, frames: 0);

    expect(tester.widget<SwitchListTile>(relativeSwitch).value, isFalse);
    expect(isListEnabled(tester), isTrue);
    await pumpFrames(tester);
  });

  testWidgets('there is no Tablet UI entry', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Tablet UI'), findsNothing);
    expect(find.text('Current Resolution'), findsOneWidget);
  });

  // At these widths the older rows still fit in the wide test font.
  // 3.12 is the largest text size of iOS.
  for (final (textScale, width) in [(2.0, 360.0), (3.12, 560.0)]) {
    testWidgets('the format row fits text of scale $textScale', (tester) async {
      // High, because the wide test font makes the rows above very tall.
      tester.view.physicalSize = Size(width, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      dateDisplay.dateDisplayStream.add(const DateDisplay(isRelative: false));

      await pumpScreen(tester, textScale: textScale);

      expect(tester.takeException(), isNull);
      // The text is not cut: the row of the list is as high as its text.
      final selected = find
          .descendant(
            of: formatList,
            matching: find.text(
              DateDisplayFormat.dayMonthName.format(DateTime.now()),
            ),
          )
          .first;
      expect(
        tester.renderObject<RenderBox>(selected).size.height,
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: selected, matching: find.byType(RichText)),
            )
            .getMaxIntrinsicHeight(double.infinity),
      );

      await tester.tap(formatList);
      await pumpFrames(tester);
      await tester.tap(
        find.byWidgetPredicate((e) {
          return e is DropdownMenuItem<DateDisplayFormat> &&
              e.value == DateDisplayFormat.dayMonthYear;
        }).last,
      );
      await pumpFrames(tester);

      expect(tester.takeException(), isNull);
      expect(
        dateDisplay.dateDisplayStream.value.format,
        DateDisplayFormat.dayMonthYear,
      );
    });
  }

  for (final isDark in [false, true]) {
    testWidgets('the switch of the theme is "Dark Mode", dark: $isDark (#372)', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        theme: isDark ? ThemeData.dark() : ThemeData.light(),
      );

      final row = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Dark Mode'),
      );
      expect(row.value, isDark);
    });
  }
}
