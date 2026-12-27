import 'dart:async';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_route/core_route.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter/foundation.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'error_reporting.dart';
import 'firebase_options.dart';
import 'isolate_error_listener.dart';
import 'screen/apps_screen.dart';
import 'screen/splash_screen.dart';
import 'screen/startup_error_screen.dart';
import 'start_services.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Service locator/dependency injector code here
  ServiceLocatorInitiator.setServiceLocatorFactory(() => GetItServiceLocator());

  final locator = ServiceLocator.asNewInstance();
  installErrorHooks(
    locator,
    isolateErrors: kIsWeb ? null : IsolateErrorListener(),
  );
  runApp(
    WrapperScreen(
      locatorBuilder: () {
        return Future(() async {
          await startServices(
            locator,
            // TODO: register module registrar here
            registrars: [
              CoreAnalyticsRegistrar(
                firebaseOptionsBuilder: () =>
                    DefaultFirebaseOptions.currentPlatform,
              ),
              CoreStorageRegistrar(),
              CoreNetworkRegistrar(),
              CoreEnvironmentRegistrar(),
              CoreRouteRegistrar(),
              DomainMangaRegistrar(),
            ],
          );
          // The app does not wait for this check, and it never throws (#321).
          unawaited(locator<SyncImageStorageUseCase>().executeAfterRestore());
          return locator;
        });
      },
      appScreenBuilder: (_, locator) => AppsScreen(locator: locator),
      splashScreenBuilder: (_) => const SplashScreen(),
      errorScreenBuilder: (context, error) => StartupErrorScreen(
        text: error.toString(),
        onTapRetry: () => WrapperScreen.restart(context),
      ),
    ),
  );
}
