// Widget test for the search filter sheet route: the filters in the
// SearchParameterExtra reach the sheet (issue #325).
//
// Run with: fvm flutter test test/src/search_param_route_test.dart
import 'package:core_route/core_route.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:feature_browse/src/route_builder.dart';
import 'package:feature_browse/src/route_path.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_locator/service_locator.dart';

void main() {
  Future<void> pumpRoute(WidgetTester tester, SearchParameterExtra extra) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: BrowseRoutePath.searchParam,
      initialExtra: extra,
      routes: BrowseRouteBuilder().routes(
        locator: GetItServiceLocator(),
        rootNavigatorKey: navigatorKey,
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('without filters the sheet shows every section', (tester) async {
    await pumpRoute(tester, const SearchParameterExtra());

    expect(find.text('Content Rating'), findsOneWidget);
  });

  testWidgets('the filters of the extra reach the sheet', (tester) async {
    await pumpRoute(
      tester,
      const SearchParameterExtra(filters: SourceFilters()),
    );

    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Content Rating'), findsNothing);
  });
}
