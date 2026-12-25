import 'package:core_analytics/core_analytics.dart';
import 'package:local_auth/local_auth.dart';
import 'package:service_locator/service_locator.dart';

import 'manager/app_lock_manager.dart';
import 'manager/date_display_manager.dart';
import 'manager/locale_manager.dart';
import 'manager/theme_manager.dart';
import 'use_case/listen_app_lock_use_case.dart';
import 'use_case/listen_date_display_use_case.dart';
import 'use_case/listen_locale_use_case.dart';
import 'use_case/listen_theme_use_case.dart';
import 'use_case/run_own_window_use_case.dart';
import 'use_case/unlock_app_use_case.dart';
import 'use_case/update_app_lock_use_case.dart';
import 'use_case/update_date_display_use_case.dart';
import 'use_case/update_locale_use_case.dart';
import 'use_case/update_theme_use_case.dart';

class CoreEnvironmentRegistrar extends Registrar {
  @override
  Future<void> register(ServiceLocator locator) async {
    final start = DateTime.timestamp();

    locator.registerLazySingletonAsync(
      () => ThemeManager.create(storage: locator()),
    );
    locator.alias<UpdateThemeUseCase, ThemeManager>();
    locator.alias<ListenThemeUseCase, ThemeManager>();

    locator.registerLazySingletonAsync(
      () => LocaleManager.create(storage: locator()),
    );
    locator.alias<UpdateLocaleUseCase, LocaleManager>();
    locator.alias<ListenLocaleUseCase, LocaleManager>();

    locator.registerLazySingletonAsync(
      () => DateDisplayManager.create(storage: locator()),
    );
    locator.alias<UpdateDateDisplayUseCase, DateDisplayManager>();
    locator.alias<ListenDateDisplayUseCase, DateDisplayManager>();

    locator.registerLazySingletonAsync(
      () => AppLockManager.create(
        storage: locator(),
        authentication: LocalAuthentication(),
        log: locator(),
      ),
      dispose: (e) => e.dispose(),
    );
    locator.alias<ListenAppLockUseCase, AppLockManager>();
    locator.alias<UpdateAppLockUseCase, AppLockManager>();
    locator.alias<UnlockAppUseCase, AppLockManager>();
    locator.alias<RunOwnWindowUseCase, AppLockManager>();

    final end = DateTime.timestamp();

    locator<LogBox>().log(
      'Register ${runtimeType.toString()}',
      id: runtimeType.toString(),
      name: 'Services',
      extra: {
        'start': start.toIso8601String(),
        'finish': end.toIso8601String(),
        'duration': end.difference(start).toString(),
      },
    );
  }

  @override
  Future<void> allReady(ServiceLocator locator) async {
    await locator.isReady<LocaleManager>();
    await locator.isReady<ThemeManager>();
    await locator.isReady<DateDisplayManager>();
    // Before the first page, so that a locked app never shows one.
    await locator.isReady<AppLockManager>();
  }
}
