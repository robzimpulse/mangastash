// LibraryScreen: the automatic library update is stored and shown (#299).
//
// Run with:
// fvm flutter test test/src/library_screen/library_screen_test.dart
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/library_screen/library_screen.dart';
import 'package:ui_more/src/library_screen/library_screen_cubit.dart';

class _FakeLibraryUpdate
    implements ListenLibraryUpdateUseCase, UpdateLibraryUpdateUseCase {
  @override
  final BehaviorSubject<LibraryUpdateSetting> libraryUpdateStream =
      BehaviorSubject.seeded(const LibraryUpdateSetting());

  @override
  Future<void> updateLibraryUpdate({
    bool? isEnabled,
    LibraryUpdateInterval? interval,
  }) async {
    libraryUpdateStream.add(
      libraryUpdateStream.value.copyWith(
        isEnabled: isEnabled,
        interval: interval,
      ),
    );
  }
}

void main() {
  late _FakeLibraryUpdate update;

  setUp(() => update = _FakeLibraryUpdate());

  /// `pumpAndSettle` never returns: ScaffoldScreen has an endless shimmer.
  Future<void> pumpFrames(WidgetTester tester, {int count = 5}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    double textScale = 1,
    int frames = 5,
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
          create: (_) => LibraryScreenCubit(
            listenLibraryUpdateUseCase: update,
            updateLibraryUpdateUseCase: update,
          ),
          child: const LibraryScreen(),
        ),
      ),
    );
    await pumpFrames(tester, count: frames);
  }

  final updateSwitch = find.widgetWithText(
    SwitchListTile,
    'Update automatically',
  );
  final intervalList = find.byType(DropdownButton<LibraryUpdateInterval>);

  DropdownButton<LibraryUpdateInterval> interval(WidgetTester tester) {
    return tester.widget(intervalList);
  }

  testWidgets('the update is off by default, every 12 hours', (tester) async {
    await pumpScreen(tester);

    expect(find.widgetWithText(AppBar, 'Library'), findsOneWidget);
    expect(find.text('Global Update'), findsOneWidget);
    expect(
      find.text(
        'Looks for new chapters when you open the app. Also uses mobile data.',
      ),
      findsOneWidget,
    );
    expect(find.text('Update every'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(updateSwitch).value, isFalse);
    expect(interval(tester).value, LibraryUpdateInterval.twelveHours);
    expect(interval(tester).onChanged, isNull);
  });

  testWidgets('switching the update on stores it and enables the interval', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(updateSwitch);
    await pumpFrames(tester);

    expect(
      update.libraryUpdateStream.value,
      const LibraryUpdateSetting(isEnabled: true),
    );
    expect(tester.widget<SwitchListTile>(updateSwitch).value, isTrue);
    expect(interval(tester).onChanged, isNotNull);
  });

  testWidgets('the list shows each interval and stores the choice', (
    tester,
  ) async {
    update.libraryUpdateStream.add(const LibraryUpdateSetting(isEnabled: true));
    await pumpScreen(tester);

    await tester.tap(intervalList);
    await pumpFrames(tester);
    for (final text in ['6 hours', '12 hours', '1 day', '3 days']) {
      expect(find.text(text), findsAtLeastNWidgets(1));
    }

    await tester.tap(find.text('1 day').last);
    await pumpFrames(tester);

    expect(
      update.libraryUpdateStream.value,
      const LibraryUpdateSetting(
        isEnabled: true,
        interval: LibraryUpdateInterval.oneDay,
      ),
    );
    expect(interval(tester).value, LibraryUpdateInterval.oneDay);
  });

  testWidgets('the first frame shows the stored setting', (tester) async {
    update.libraryUpdateStream.add(
      const LibraryUpdateSetting(
        isEnabled: true,
        interval: LibraryUpdateInterval.threeDays,
      ),
    );

    await pumpScreen(tester, frames: 0);

    expect(tester.widget<SwitchListTile>(updateSwitch).value, isTrue);
    expect(interval(tester).value, LibraryUpdateInterval.threeDays);
    await pumpFrames(tester);
  });

  // 3.12 is the largest text size of iOS.
  for (final (textScale, width) in [(2.0, 360.0), (3.12, 560.0)]) {
    testWidgets('the interval row fits text of scale $textScale', (
      tester,
    ) async {
      // High, because the wide test font makes the rows very tall.
      tester.view.physicalSize = Size(width, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      update.libraryUpdateStream.add(
        const LibraryUpdateSetting(isEnabled: true),
      );

      await pumpScreen(tester, textScale: textScale);

      expect(tester.takeException(), isNull);
      // The text is not cut: the row of the list is as high as its text.
      final selected = find
          .descendant(of: intervalList, matching: find.text('12 hours'))
          .first;
      expect(
        tester.renderObject<RenderBox>(selected).size.height,
        tester
            .renderObject<RenderParagraph>(
              find.descendant(of: selected, matching: find.byType(RichText)),
            )
            .getMaxIntrinsicHeight(double.infinity),
      );

      await tester.tap(intervalList);
      await pumpFrames(tester);
      await tester.tap(find.text('6 hours').last);
      await pumpFrames(tester);

      expect(tester.takeException(), isNull);
      expect(
        update.libraryUpdateStream.value.interval,
        LibraryUpdateInterval.sixHours,
      );
    });
  }
}
