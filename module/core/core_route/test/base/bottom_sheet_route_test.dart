// BottomSheetRoute: the sheet follows the window, also after a rotation (#374).
//
// Run with: fvm flutter test test/base/bottom_sheet_route_test.dart
import 'package:core_route/core_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const portrait = Size(393, 852);
  const portraitNotch = FakeViewPadding(top: 59, bottom: 34);
  const landscape = Size(852, 393);
  const landscapeNotch = FakeViewPadding(left: 59, right: 59, bottom: 21);

  void resize(WidgetTester tester, Size size, FakeViewPadding padding) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
  }

  /// Opens a sheet with more content than the window is high.
  Future<void> open(WidgetTester tester, {required bool isScrollControlled}) {
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Navigator(
          onDidRemovePage: (_) {},
          pages: [
            const MaterialPage<void>(child: Scaffold()),
            BottomSheetRoute<void>(
              isScrollControlled: isScrollControlled,
              child: (_, controller) => ListView.builder(
                controller: controller,
                itemCount: 60,
                itemBuilder: (_, index) =>
                    SizedBox(height: 40, child: Text('Row $index')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The sheet after the user pulled it up as far as it goes.
  Future<Rect> pullUp(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    return tester.getRect(
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Material),
          )
          .first,
    );
  }

  testWidgets('from landscape to portrait it can use the whole height', (
    tester,
  ) async {
    resize(tester, landscape, landscapeNotch);
    await open(tester, isScrollControlled: true);
    await pullUp(tester);

    resize(tester, portrait, portraitNotch);

    expect(
      await pullUp(tester),
      const Rect.fromLTRB(0, 59, 393, 852),
    );
  });

  testWidgets('from portrait to landscape it stays in the window', (
    tester,
  ) async {
    resize(tester, portrait, portraitNotch);
    await open(tester, isScrollControlled: true);
    expect(
      await pullUp(tester),
      const Rect.fromLTRB(0, 59, 393, 852),
    );

    resize(tester, landscape, landscapeNotch);

    final sheet = await pullUp(tester);
    expect(sheet.top, 0);
    expect(sheet.bottom, 393);
  });

  testWidgets('a sheet without scroll control follows the window too', (
    tester,
  ) async {
    resize(tester, landscape, landscapeNotch);
    await open(tester, isScrollControlled: false);
    await pullUp(tester);

    resize(tester, portrait, portraitNotch);

    // Flutter gives such a sheet 9/16 of the height below the status bar.
    expect((await pullUp(tester)).height, closeTo((852 - 59) * 9 / 16, 1));
  });

  testWidgets('a wide window gives a wide sheet', (tester) async {
    resize(tester, const Size(1200, 800), FakeViewPadding.zero);
    await open(tester, isScrollControlled: true);

    expect((await pullUp(tester)).width, 1200);
  });
}
