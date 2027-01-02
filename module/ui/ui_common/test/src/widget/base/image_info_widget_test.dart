// ImageInfoWidget: the icon or the ring of an image that is missing fits into
// its box, also into a small one (#370).
//
// Run with: fvm flutter test test/src/widget/base/image_info_widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  for (final (box, expected) in [(16.0, 16.0), (24.0, 24.0), (100.0, 32.0)]) {
    Future<void> pumpBox(WidgetTester tester, Widget child) {
      return tester.pumpWidget(
        MaterialApp(
          home: Center(child: SizedBox.square(dimension: box, child: child)),
        ),
      );
    }

    testWidgets('the ring is $expected wide in a box of $box', (tester) async {
      await pumpBox(tester, ImageInfoWidget.loading(url: 'u', progress: 0.5));

      final ring = tester.getRect(find.byType(CircularProgressIndicator));
      expect(ring.size, Size.square(expected));
    });

    testWidgets('the error icon fits into a box of $box', (tester) async {
      await pumpBox(tester, ImageInfoWidget.error(url: 'u', error: 'e'));

      final icon = tester.getRect(find.byIcon(Icons.error));
      expect(icon.size, Size.square(box < 24 ? box : 24));
    });
  }

  testWidgets('a loading page of the reader is 64 high', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(children: [ImageInfoWidget.loading(url: 'u')]),
      ),
    );

    expect(tester.getSize(find.byType(ImageInfoWidget)).height, 64);
  });

  testWidgets('a wide page shows the error and Retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ImageInfoWidget.error(
                url: 'https://host/1.jpg',
                error: 'no connection',
                onTapRefresh: () => retries++,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('no connection (https://host/1.jpg)'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });
}
