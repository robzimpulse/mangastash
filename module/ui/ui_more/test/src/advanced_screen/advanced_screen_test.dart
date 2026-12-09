// Widget tests for AdvancedScreen's database navigation callbacks (#222):
// the screen no longer knows AppDatabase/DatabaseViewer, it only reports taps
// so feature_more's route builder can navigate.
//
// Run with: fvm flutter test test/src/advanced_screen/advanced_screen_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui_more/src/advanced_screen/advanced_screen.dart';

class _MockLogBox extends Mock implements LogBox {}

class _MockHeadlessWebviewUseCase extends Mock
    implements HeadlessWebviewUseCase {}

class _MockVisibleWebviewGuard extends Mock implements VisibleWebviewGuard {}

void main() {
  late _MockLogBox logBox;

  setUp(() {
    logBox = _MockLogBox();
  });

  /// Pumps several frames: ScaffoldScreen's shimmer animates forever, so
  /// [WidgetTester.pumpAndSettle] cannot be used.
  Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    VoidCallback? onTapDatabaseViewer,
    VoidCallback? onTapDatabaseDiagnostic,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdvancedScreen(
          logBox: logBox,
          webview: _MockHeadlessWebviewUseCase(),
          guard: _MockVisibleWebviewGuard(),
          onTapDatabaseViewer: onTapDatabaseViewer,
          onTapDatabaseDiagnostic: onTapDatabaseDiagnostic,
        ),
      ),
    );
    await pumpFrames(tester);
  }

  testWidgets('tapping Database Diagnostic calls onTapDatabaseDiagnostic', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(tester, onTapDatabaseDiagnostic: () => calls++);

    await tester.tap(find.text('Database Diagnostic'));
    await pumpFrames(tester);

    expect(calls, 1);
  });

  testWidgets('tapping the database viewer tile calls onTapDatabaseViewer', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(tester, onTapDatabaseViewer: () => calls++);

    await tester.tap(find.text('Database Inspector'));
    await pumpFrames(tester);

    expect(calls, 1);
  });
}
