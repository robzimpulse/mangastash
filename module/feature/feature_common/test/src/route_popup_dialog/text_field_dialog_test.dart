// Tests for TextFieldDialog's controller lifecycle (issue #221): the body
// State owns the controller, so typed text survives rebuilds and neither a
// submit nor a rebuild can touch a disposed controller — the old inline
// builder created a bare controller, never disposed it on barrier dismiss,
// wiped typed text on rebuilds (keyboard insets), and disposed it BEFORE
// onSubmitted while the TextField was still mounted.
//
// Run: fvm flutter test test/src/route_popup_dialog/text_field_dialog_test.dart
import 'package:feature_common/src/route_popup_dialog/text_field_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_locator/service_locator.dart';

class _FakeServiceLocator extends Fake implements ServiceLocator {}

void main() {
  final submitted = <String>[];

  Widget app() => MaterialApp(
    home: Navigator(
      // The dialog page is popped by the caller's onSubmitted callback
      // (context.pop) — the callback never runs in these tests, so the
      // pages handling here is a no-op.
      onDidRemovePage: (_) {},
      pages: [
        const MaterialPage(child: Scaffold(body: SizedBox.shrink())),
        TextFieldDialog(
          // The dialog body never touches the locator.
          locator: _FakeServiceLocator(),
          title: 'Add Manga',
          onSubmitted: submitted.add,
        ),
      ],
    ),
  );

  setUp(submitted.clear);

  testWidgets('submit passes the typed text and keeps the field alive (#221)', (
    tester,
  ) async {
    await tester.pumpWidget(app());

    await tester.enterText(find.byType(TextField), 'https://example.com/manga');
    await tester.tap(find.text('Submit'));
    await tester.pump();

    expect(submitted, ['https://example.com/manga']);
    // The TextField is still mounted with a LIVE controller: a rebuild must
    // not throw "used after being disposed" and must not wipe the text.
    expect(find.text('https://example.com/manga'), findsOneWidget);

    // A second submit is as safe as the first (#221: the old code disposed
    // the controller on the first submit).
    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(submitted, hasLength(2));
  });

  testWidgets('typed text survives a rebuild (#221)', (tester) async {
    await tester.pumpWidget(app());

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();

    // Any inherited-change rebuild (a keyboard inset bumps viewInsets)
    // reran the old builder and recreated the controller, wiping the text.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.pump();

    expect(find.text('hello'), findsOneWidget);
    expect(find.text(''), findsNothing);
  });
}
