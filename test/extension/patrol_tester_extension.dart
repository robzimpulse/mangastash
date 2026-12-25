// testScreen: the shared patrol harness for root-app widget tests. It sets up
// a GetIt locator (reassignment allowed), fake platform channels, in-memory
// shared preferences, an in-memory database executor and mocked caches, and
// registers the same registrars as main.dart before pumping WrapperScreen.
//
// SourceRegistry (issue #115) is re-registered with a loadAsset that never
// touches the file system: the real one reads the bundled source scripts via
// rootBundle, which flutter_test serves from disk — and every dart:io File
// here is the FakeFile of FakeIOOverride. No source scripts are loaded, so
// only the built-in MangaDex source exists in these tests.
//
// Usage: `testScreen('description', onRunTest: (locator, $) async { ... });`
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_route/core_route.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:drift/drift.dart';
import 'package:feature_common/feature_common.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mangastash/screen/apps_screen.dart';
import 'package:mangastash/screen/error_screen.dart';
import 'package:mangastash/screen/splash_screen.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:service_locator/service_locator.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/universal_io.dart';

import '../fake/fake_directory.dart';
import '../fake/fake_file.dart';
import '../fake/fake_io_override.dart';
import '../fake/fake_method_channel.dart';
import '../mock/mock_storage_manager.dart';

typedef OnRunTest = Future<void> Function(ServiceLocator l, PatrolTester $);

typedef OnSetupTest = Future<void> Function(ServiceLocator l);

void testScreen(
  String description, {
  OnSetupTest? onSetupTest,
  required OnRunTest onRunTest,
  double width = 400,
  double height = 800,
  double dpi = 2.625,
  double textScaleFactor = 1.1,
}) {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  patrolWidgetTest(description, ($) async {
    // Set in each test, not when the test is declared: a test of another file
    // that ran before can have set its own factory (tool/ci_tests.dart).
    ServiceLocatorInitiator.setServiceLocatorFactory(
      () => GetItServiceLocator()..setAllowReassignment(true),
    );
    $.tester.view.physicalSize = Size(width * dpi, height * dpi);
    await $.tester.binding.setSurfaceSize(Size(width * dpi, height * dpi));
    $.tester.view.devicePixelRatio = dpi;
    $.tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;

    // CI runs all test files in one process (tool/ci_tests.dart), so the next
    // file must not get this size and text scale.
    addTearDown($.tester.view.reset);
    addTearDown(() => $.tester.binding.setSurfaceSize(null));
    addTearDown($.tester.platformDispatcher.clearTextScaleFactorTestValue);

    TestWidgetsFlutterBinding.ensureInitialized();
    final locator = ServiceLocator.asNewInstance();

    final binding = $.tester.binding.defaultBinaryMessenger;
    final methodChannel = FakeMethodChannel(
      onChannelsChanged: (channels) {
        for (final channel in channels.entries) {
          binding.setMockMethodCallHandler(channel.key, channel.value);
        }
      },
      onChannelTriggered: (channel, method) {
        return binding.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(method),
          (_) {},
        );
      },
    );

    methodChannel.addChannel(
      channel: MethodChannel('plugins.flutter.io/path_provider'),
      handler: (method) async {
        switch (method.method) {
          case 'getApplicationDocumentsDirectory':
            return '/getApplicationDocumentsDirectory';
          case 'getTemporaryDirectory':
            return '/getTemporaryDirectory';
        }

        throw Exception(
          'Unhandled [${method.method}] with argument [${method.arguments}]',
        );
      },
    );

    /// Native side of the app lock (#301). Without an answer the lock logs an
    /// error after the test ended.
    methodChannel.addChannel(
      channel: MethodChannel('com.robzimpulse.mangastash/preview'),
      handler: (method) async => null,
    );

    /// set initial values for shared preferences
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();

    /// set initial values for shared preferences for legacy code
    /// ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});

    await IOOverrides.runWithIOOverrides(() async {
      await $.tester.runAsync(() async {
        locator.registerSingleton(methodChannel);

        // TODO: register module registrar here
        await locator.registerRegistrar(CoreAnalyticsRegistrar());
        await locator.registerRegistrar(CoreStorageRegistrar());
        await locator.registerRegistrar(CoreNetworkRegistrar());
        await locator.registerRegistrar(CoreEnvironmentRegistrar());
        await locator.registerRegistrar(CoreRouteRegistrar());
        await locator.registerRegistrar(DomainMangaRegistrar());

        locator.registerSingleton<Executor>(MemoryExecutor());
        locator.registerSingleton<ImagesCacheManager>(MockImagesCacheManager());
        locator.registerSingleton<HtmlCacheManager>(MockHtmlCacheManager());
        locator.registerSingleton<SearchChapterCacheManager>(
          MockSearchChapterCacheManager(),
        );
        locator.registerSingleton<SearchMangaCacheManager>(
          MockSearchMangaCacheManager(),
        );
        locator.registerLazySingletonAsync<SourceRegistry>(
          () async {
            final registry = await SourceRegistry.create(
              dao: locator(),
              runner: locator(),
              loadAsset: (path) => Future.error(StateError('no asset $path')),
            );
            Sources.bind(registry);
            return registry;
          },
          dispose: (registry) async {
            Sources.unbind(registry);
            await registry.close();
          },
        );

        await onSetupTest?.call(locator);

        await locator.allReady();
      });

      await $.pumpWidget(
        WrapperScreen(
          locatorBuilder: () => Future.value(locator),
          appScreenBuilder: (_, locator) {
            return AppsScreen(locator: locator, setupError: (logbox) {});
          },
          splashScreenBuilder: (_) {
            return const SplashScreen();
          },
          errorScreenBuilder: (_, error) {
            return ErrorScreen(text: error.toString());
          },
        ),
      );
      await $.pumpAndTrySettle();
      await onRunTest.call(locator, $);
      await $.pumpAndTrySettle();
    }, FakeIOOverride(directory: FakeDirectory(), file: FakeFile()));
    await $.tester.runAsync(() => locator.reset());
    debugDefaultTargetPlatformOverride = null;
  });
}
