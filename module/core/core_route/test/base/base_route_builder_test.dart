// BaseRouteBuilder: the routes of several features are joined in the order of
// the features, and each feature gets the same services, navigator key and
// observers.
//
// Run with: fvm flutter test test/base/base_route_builder_test.dart
import 'package:core_route/core_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_locator/service_locator.dart';

class _FakeServiceLocator extends Fake implements ServiceLocator {}

/// A feature with the root page `/name` and the pages `/name/a` and `/name/b`.
/// It adds what it receives to [received].
class _Feature extends BaseRouteBuilder {
  _Feature(this.name);

  final String name;

  final received = <Object?>{};

  @override
  RouteBase root({
    required ServiceLocator locator,
    ValueGetter<List<NavigatorObserver>>? observers,
  }) {
    received.addAll([locator, observers]);
    return _route('/$name');
  }

  @override
  List<RouteBase> routes({
    required ServiceLocator locator,
    required GlobalKey<NavigatorState> rootNavigatorKey,
  }) {
    received.addAll([locator, rootNavigatorKey]);
    return [_route('/$name/a'), _route('/$name/b')];
  }

  GoRoute _route(String path) {
    return GoRoute(path: path, builder: (_, _) => const SizedBox.shrink());
  }
}

void main() {
  final locator = _FakeServiceLocator();
  final key = GlobalKey<NavigatorState>();
  List<NavigatorObserver> observers() => const [];

  late List<_Feature> features;

  setUp(() => features = [_Feature('library'), _Feature('more')]);

  List<String> paths(List<RouteBase> routes) {
    return [for (final route in routes) (route as GoRoute).path];
  }

  test('the root pages keep the order of the features', () {
    final routes = features.aggregatedRoot(
      locator: locator,
      observers: observers,
    );

    expect(paths(routes), ['/library', '/more']);
    for (final feature in features) {
      expect(feature.received, {locator, observers});
    }
  });

  test('the other pages keep the order of the features', () {
    final routes = features.aggregatedRoutes(
      locator: locator,
      rootNavigatorKey: key,
    );

    expect(
      paths(routes),
      ['/library/a', '/library/b', '/more/a', '/more/b'],
    );
    for (final feature in features) {
      expect(feature.received, {locator, key});
    }
  });

  test('all pages: each feature gives its root page first', () {
    final routes = features.aggregatedAllRoutes(
      locator: locator,
      rootNavigatorKey: key,
      observers: observers,
    );

    expect(
      paths(routes),
      ['/library', '/library/a', '/library/b', '/more', '/more/a', '/more/b'],
    );
    for (final feature in features) {
      expect(feature.received, {locator, observers, key});
    }
  });
}
