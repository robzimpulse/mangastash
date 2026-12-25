// Widget test for MangaSearchParamConfiguratorScreen: `create` hands the
// filters of the source to the filter widget (issue #325).
//
// Run with: fvm flutter test test/src/manga_search_param_configurator_screen/manga_search_param_configurator_screen_test.dart
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_browse/src/manga_search_param_configurator_screen/manga_search_param_configurator_screen.dart';
import 'package:ui_common/ui_common.dart';

void main() {
  Future<void> pumpScreen(WidgetTester tester, {SourceFilters? filters}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MangaSearchParamConfiguratorScreen.create(
            locator: GetItServiceLocator(),
            filters: filters,
          ),
        ),
      ),
    );
  }

  testWidgets('without filters shows every section', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Content Rating'), findsOneWidget);
  });

  testWidgets('hides the sections the source does not support', (
    tester,
  ) async {
    await pumpScreen(tester, filters: const SourceFilters());

    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Content Rating'), findsNothing);
  });
}
