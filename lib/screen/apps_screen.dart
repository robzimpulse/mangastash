import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:core_storage/core_storage.dart';
import 'package:ios_willpop_transition_theme/ios_willpop_transition_theme.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import '../app_theme.dart';
import '../main_path.dart';
import '../main_route.dart';
import 'app_lock_gate.dart';

class AppsScreen extends StatefulWidget {
  final ServiceLocator locator;

  /// expose handler for setting up crash logger since overriding
  /// [PlatformDispatcher] or [FlutterError] caused issue on unit test
  final ValueSetter<LogBox> setupError;

  const AppsScreen({
    super.key,
    required this.locator,
    required this.setupError,
  });

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
  late final ListenThemeUseCase _listenThemeUseCase = widget.locator();

  late final ListenDateDisplayUseCase _listenDateDisplayUseCase =
      widget.locator();

  late final RouterConfig<Object> _routerConfig;

  late final ThemeData _lightTheme = _themeLight().copyWith(
    pageTransitionsTheme: _transition(),
  );

  late final ThemeData _darkTheme = _themeDark().copyWith(
    pageTransitionsTheme: _transition(),
  );

  @override
  void initState() {
    super.initState();

    final rootNavigatorKey = GlobalKey<NavigatorState>();
    final LogBox logBox = widget.locator();
    final DatabaseViewer viewer = widget.locator();
    final routes = MainRouteBuilder();
    _routerConfig = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: MainPath.main,
      // Restores the route stack (including the active shell branch) across
      // hot restarts and process death instead of always landing on the
      // hardcoded `/` redirect target (#130).
      restorationScopeId: 'rootRouter',
      onException: (context, state, router) {
        // `go` (not `push`) so the error page replaces the broken
        // destination: back must leave the error, not return to it (#130).
        router.go(
          MainPath.notFound,
          extra: 'Path Not Found (${state.uri.toString()})',
        );
      },
      routes: routes.allRoutes(
        locator: widget.locator,
        rootNavigatorKey: rootNavigatorKey,
        // TODO: add observer here
        observers: () => [logBox.observer],
      ),
      observers: [logBox.observer, viewer.navigatorObserver],
    );

    widget.setupError(widget.locator.get());
  }

  PageTransitionsTheme _transition() {
    return const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: IOSWillPopTransitionsBuilder(),
        TargetPlatform.android: IOSWillPopTransitionsBuilder(),
      },
    );
  }

  // taken from https://rydmike.com/flexcolorscheme/themesplayground-latest/
  ThemeData _themeLight() {
    return appLightTheme();
  }

  // taken from https://rydmike.com/flexcolorscheme/themesplayground-latest/
  ThemeData _themeDark() {
    return appDarkTheme();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ThemeData>(
      stream: _listenThemeUseCase.themeDataStream,
      builder: (context, snapshot) {
        final isDarkMode = snapshot.data?.brightness == Brightness.dark;
        return MaterialApp.router(
          title: 'Manga Stash',
          debugShowCheckedModeBanner: false,
          routerConfig: _routerConfig,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            return AppLockGate(
              listenAppLockUseCase: widget.locator(),
              unlockAppUseCase: widget.locator(),
              child: StreamBuilder<DateDisplay>(
                stream: _listenDateDisplayUseCase.dateDisplayStream,
                initialData: _listenDateDisplayUseCase.dateDisplayStream.value,
                builder: (context, snapshot) {
                  return DateDisplayScope(
                    display: snapshot.data ?? const DateDisplay(),
                    child: ResponsiveBreakpoints.builder(
                      breakpoints: const [
                        Breakpoint(start: 0, end: 450, name: MOBILE),
                        Breakpoint(start: 451, end: 800, name: TABLET),
                        Breakpoint(start: 801, end: 1280, name: DESKTOP),
                        Breakpoint(start: 1281, end: double.infinity, name: '4K'),
                      ],
                      child: child ?? const SizedBox.shrink(),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}
