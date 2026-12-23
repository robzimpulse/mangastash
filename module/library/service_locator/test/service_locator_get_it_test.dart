import 'package:flutter_test/flutter_test.dart';
import 'package:service_locator/service_locator.dart';

/// Verifies [GetItServiceLocator] delegates to get_it correctly.
void main() {
  group('GetItServiceLocator.pushNewScope', () {
    test('passes itself to init and scopes registrations', () async {
      final locator = GetItServiceLocator();
      ServiceLocator? received;

      locator.pushNewScope(
        init: (loc) {
          received = loc;
          loc.registerSingleton<String>('scoped');
        },
      );

      expect(received, same(locator));
      expect(locator.get<String>(), 'scoped');
      await locator.popScope();
      expect(locator.isRegistered<String>(), isFalse);
    });

    test('works without an init callback', () async {
      final locator = GetItServiceLocator();
      locator.registerSingleton<String>('base');

      locator.pushNewScope(scopeName: 'child');

      expect(locator.get<String>(), 'base');
      expect(locator.currentScopeName, 'child');
      await locator.popScope();
      expect(locator.currentScopeName, isNot('child'));
    });
  });

  group('GetItServiceLocator delegations', () {
    late GetItServiceLocator locator;

    setUp(() {
      locator = GetItServiceLocator();
    });

    tearDown(() async {
      await locator.reset();
    });

    test('registerFactory creates a new instance per call', () {
      var count = 0;
      locator.registerFactory<int>(() => ++count);

      expect(locator.get<int>(), 1);
      expect(locator.get<int>(), 2);
    });

    test('registerLazySingleton creates one instance on first get', () {
      var count = 0;
      locator.registerLazySingleton<int>(() => ++count);

      expect(locator.get<int>(), 1);
      expect(locator.get<int>(), 1);
    });

    test('isRegistered reports registration state', () {
      expect(locator.isRegistered<String>(), isFalse);
      locator.registerSingleton<String>('value');
      expect(locator.isRegistered<String>(), isTrue);
    });

    test('alias resolves a second type to the same registration', () {
      locator.registerSingleton<List<int>>(<int>[1, 2, 3]);
      locator.alias<Iterable<int>, List<int>>();

      expect(locator<Iterable<int>>(), same(locator<List<int>>()));
    });

    test('call resolves like get', () {
      locator.registerSingleton<String>('hello');

      expect(locator<String>(), 'hello');
    });

    test('allReadySync reflects synchronous singletons', () {
      locator.registerSingleton<String>('ready');

      expect(locator.allReadySync(), isTrue);
    });

    test('unregister removes a registration', () async {
      locator.registerSingleton<String>('value');
      expect(locator.isRegistered<String>(), isTrue);

      await locator.unregister<String>();

      expect(locator.isRegistered<String>(), isFalse);
    });

    test('reset clears registrations', () async {
      locator.registerSingleton<String>('value');
      await locator.reset();

      expect(locator.isRegistered<String>(), isFalse);
    });

    test('getAsync returns registered async singleton', () async {
      locator.registerSingletonAsync<String>(() async => 'async');
      await locator.allReady();

      final value = await locator.getAsync<String>();
      expect(value, 'async');
    });

    test('registerLazySingletonAsync creates on first getAsync', () async {
      var count = 0;
      locator.registerLazySingletonAsync<int>(() async => ++count);

      expect(await locator.getAsync<int>(), 1);
      expect(await locator.getAsync<int>(), 1);
    });

    test('registerFactoryAsync creates per getAsync call', () async {
      var count = 0;
      locator.registerFactoryAsync<int>(() async => ++count);

      expect(await locator.getAsync<int>(), 1);
      expect(await locator.getAsync<int>(), 2);
    });

    test('popScope removes scope registrations', () async {
      locator.registerSingleton<String>('base');
      locator.pushNewScope();
      locator.registerSingleton<int>(7);
      expect(locator.isRegistered<int>(), isTrue);

      await locator.popScope();

      expect(locator.isRegistered<int>(), isFalse);
      expect(locator.get<String>(), 'base');
    });

    test('isRegistered respects instanceName', () {
      locator.registerSingleton<String>('a', instanceName: 'one');
      expect(locator.isRegistered<String>(instanceName: 'one'), isTrue);
      expect(locator.isRegistered<String>(instanceName: 'two'), isFalse);
    });

    test('unregister by instance removes registration', () async {
      const value = 'value';
      locator.registerSingleton<String>(value);
      expect(locator.isRegistered<String>(), isTrue);

      await locator.unregister<String>(instance: value);

      expect(locator.isRegistered<String>(), isFalse);
    });

    test('resetLazySingleton recreates on next access', () async {
      var count = 0;
      locator.registerLazySingleton<int>(() => ++count);
      expect(locator.get<int>(), 1);

      await locator.resetLazySingleton<int>();

      expect(locator.get<int>(), 2);
    });

    test('onScopeChanged setter is delegated', () {
      void handler(bool pushed) {}
      locator.onScopeChanged = handler;
      expect(locator.onScopeChanged, same(handler));
    });

    test('setAllowReassignment allows re-registering', () {
      locator.setAllowReassignment(true);
      locator.registerSingleton<String>('first');
      locator.registerSingleton<String>('second');
      expect(locator.get<String>(), 'second');
    });

    test('allReady completes for sync registrations', () async {
      locator.registerSingleton<String>('ready');
      await locator.allReady();
    });

    test('isReadySync reports ready state for async singleton', () async {
      locator.registerSingletonAsync<String>(() async => 'ready');
      await locator.allReady();
      expect(locator.isReadySync<String>(), isTrue);
    });

    test('resetLazySingleton by instance recreates', () async {
      var count = 0;
      locator.registerLazySingleton<int>(() => ++count);
      final first = locator.get<int>();
      expect(first, 1);

      await locator.resetLazySingleton<int>(instance: first);

      expect(locator.get<int>(), 2);
    });
  });

  group('ServiceLocatorX.getOrNull', () {
    test('getOrNull uses the instance name', () async {
      final locator = GetItServiceLocator();
      locator.registerSingleton<String>('named', instanceName: 'a');

      expect(locator.getOrNull<String>(instanceName: 'a'), 'named');
      expect(locator.getOrNull<String>(), isNull);
      expect(locator.getOrNull<String>(instanceName: 'b'), isNull);
      await locator.reset();
    });
  });
}
