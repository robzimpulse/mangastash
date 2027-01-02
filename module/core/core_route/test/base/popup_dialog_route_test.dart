// PopupDialogRoute: a page of the router that shows a dialog above the page
// before it, and that only a cancelable one closes with a tap outside.
//
// Run with: fvm flutter test test/base/popup_dialog_route_test.dart
import 'package:core_route/core_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Opens the dialog with the router, and gives its result to [onResult].
  Future<void> open(
    WidgetTester tester, {
    bool cancelable = true,
    ValueSetter<String?>? onResult,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Page')),
        GoRoute(
          path: '/dialog',
          pageBuilder: (_, _) => PopupDialogRoute<String>(
            cancelable: cancelable,
            child: (context) => AlertDialog(
              title: const Text('Question'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop('yes'),
                  child: const Text('Yes'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push<String>('/dialog').then((value) => onResult?.call(value));
    await tester.pumpAndSettle();
  }

  testWidgets('it shows above the page and returns the answer', (tester) async {
    final results = <String?>[];
    await open(tester, onResult: results.add);
    expect(find.text('Question'), findsOneWidget);
    expect(find.text('Page'), findsOneWidget);

    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();

    expect(find.text('Question'), findsNothing);
    expect(results, ['yes']);
  });

  testWidgets('a tap outside closes it without an answer', (tester) async {
    final results = <String?>[];
    await open(tester, onResult: results.add);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.text('Question'), findsNothing);
    expect(results, [null]);
  });

  testWidgets('a tap outside does not close one that needs an answer', (
    tester,
  ) async {
    await open(tester, cancelable: false);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.text('Question'), findsOneWidget);
  });
}
