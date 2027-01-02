// Tests for RecrawlUseCase: it opens the URL in the visible webview and evicts
// the cached script results of the URL only after the session closed. An error
// of either step is only logged (#371).
//
// Run with: fvm flutter test test/use_case/recrawl/recrawl_use_case_test.dart
import 'dart:async';

import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart';
import 'package:domain_manga/src/use_case/recrawl_use_case.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockLogBox extends Mock implements analytics.LogBox {}

class MockRunner extends Mock implements RunSourceScriptUseCase {}

void main() {
  late MockRunner runner;

  setUp(() {
    runner = MockRunner();
    when(() => runner.evict(url: any(named: 'url'))).thenAnswer((_) async {});
  });

  Future<BuildContext> pumpContext(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    return tester.element(find.byType(SizedBox));
  }

  testWidgets('evicts the url only after the visible session closed', (
    tester,
  ) async {
    final context = await pumpContext(tester);
    final session = Completer<void>();
    final opened = <Uri>[];
    final useCase = RecrawlUseCase(
      logBox: MockLogBox(),
      runner: runner,
      openWebview: (_, uri) {
        opened.add(uri);
        return session.future;
      },
    );

    final done = useCase.execute(context: context, url: 'https://x/p');
    await tester.pump();

    expect(opened, [Uri.parse('https://x/p')]);
    verifyNever(() => runner.evict(url: any(named: 'url')));

    session.complete();
    await done;

    verify(() => runner.evict(url: 'https://x/p')).called(1);
  });

  for (final step in ['webview', 'cache']) {
    testWidgets('an error of the $step is only logged (#371)', (
      tester,
    ) async {
      final context = await pumpContext(tester);
      final error = StateError('$step failed');
      final storage = analytics.Storage(
        liveDataStorage: analytics.MemoryStorage(),
      );
      final logBox = MockLogBox();
      when(() => logBox.storage).thenReturn(storage);
      when(() => runner.evict(url: any(named: 'url'))).thenAnswer(
        (_) async => throw error,
      );
      final useCase = RecrawlUseCase(
        logBox: logBox,
        runner: runner,
        openWebview: (_, _) async => step == 'webview' ? throw error : null,
      );

      await useCase.execute(context: context, url: 'https://x/p');

      final entry =
          storage.liveStorage.data.single as analytics.LogEntryModel;
      expect(entry.error, contains('$step failed'));
    });
  }
}
