// MoreRouteBuilder: GoRoutes of the More tab and the Settings pages. Aggregated
// in lib/main_route.dart; Browse opens the source list (issue #115) through
// `onTapSources`, and the source list opens the source editor
// (MoreRoutePath.sourceEditor, query params `id`, `function`, `url`).
import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:core_storage/core_storage.dart';
import 'package:feature_common/feature_common.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_more/ui_more.dart';
import 'package:url_launcher/url_launcher.dart';

import 'route_path.dart';

class MoreRouteBuilder extends BaseRouteBuilder {
  @override
  GoRoute root({
    required ServiceLocator locator,
    ValueGetter<List<NavigatorObserver>>? observers,
  }) {
    return GoRoute(
      path: MoreRoutePath.more,
      name: MoreRoutePath.more,
      pageBuilder: (context, state) {
        return NoTransitionPage(
          name: MoreRoutePath.more,
          child: MoreScreen.create(
            locator: locator,
            onTapSetting: () => context.push(MoreRoutePath.setting),
            onTapStatistic: () => context.push(MoreRoutePath.statistic),
            onTapDataStorage: () => context.push(MoreRoutePath.dataStorage),
            onTapQueue: () => context.push(MoreRoutePath.queue),
            onTapAbout: () => context.push(MoreRoutePath.aboutUs),
          ),
        );
      },
    );
  }

  @override
  List<RouteBase> routes({
    required ServiceLocator locator,
    required GlobalKey<NavigatorState> rootNavigatorKey,
  }) {
    return [
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.aboutUs,
        name: MoreRoutePath.aboutUs,
        builder: (context, state) => AboutScreen.create(
          locator: locator,
          icon: const AssetImage('assets/branding/icon.png'),
          onOpenLink: (uri) {
            return launchUrl(uri, mode: LaunchMode.externalApplication);
          },
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.advanced,
        name: MoreRoutePath.advanced,
        builder: (context, state) => AdvancedScreen.create(
          locator: locator,
          onTapDatabaseViewer: () => locator<DatabaseViewer>().navigateToViewer(
            database: locator<AppDatabase>(),
          ),
          onTapDatabaseDiagnostic: () => locator<AppDatabase>().diagnostic(
            context: context,
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.appearance,
        name: MoreRoutePath.appearance,
        builder: (context, state) => AppearanceScreen.create(locator: locator),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.dataStorage,
        name: MoreRoutePath.dataStorage,
        builder: (context, state) {
          return DataStorageScreen.create(
            locator: locator,
            onUpdateRootPathConfirmation: () {
              return context.pushNamed<bool>(
                CommonRoutePath.confirmation,
                queryParameters: {
                  CommonQueryParam.title: 'Change Storage Location',
                  CommonQueryParam.content:
                      'Your download and backup data will be lost, '
                      'are you sure want to change storage location? ',
                  CommonQueryParam.negativeButtonText: 'No',
                  CommonQueryParam.positiveButtonText: 'Yes',
                },
              );
            },
            onRestoreBackupConfirmation: () {
              return context.pushNamed<bool>(
                CommonRoutePath.confirmation,
                queryParameters: {
                  CommonQueryParam.title: 'Restore Data',
                  CommonQueryParam.content:
                      'Your current download and backup data will be replaced '
                      'with backup data, are you sure want to restore this? ',
                  CommonQueryParam.negativeButtonText: 'No',
                  CommonQueryParam.positiveButtonText: 'Yes',
                },
              );
            },
            onDeleteBackupConfirmation: () {
              return context.pushNamed<bool>(
                CommonRoutePath.confirmation,
                queryParameters: {
                  CommonQueryParam.title: 'Delete Backup Data',
                  CommonQueryParam.content:
                      'are you sure want to delete this data? ',
                  CommonQueryParam.negativeButtonText: 'No',
                  CommonQueryParam.positiveButtonText: 'Yes',
                },
              );
            },
            onClearImageCacheConfirmation: () {
              return context.pushNamed<bool>(
                CommonRoutePath.confirmation,
                queryParameters: {
                  CommonQueryParam.title: 'Clear Image Cache',
                  CommonQueryParam.content:
                      'Clear the image cache? Downloaded pages that are still '
                      'in the cache are removed too.',
                  CommonQueryParam.negativeButtonText: 'No',
                  CommonQueryParam.positiveButtonText: 'Yes',
                },
              );
            },
            onClearImageStorageConfirmation: () {
              return context.pushNamed<bool>(
                CommonRoutePath.confirmation,
                queryParameters: {
                  CommonQueryParam.title: 'Delete Image Storage',
                  CommonQueryParam.content:
                      'Delete all stored images? Downloaded chapters must be '
                      'downloaded again.',
                  CommonQueryParam.negativeButtonText: 'No',
                  CommonQueryParam.positiveButtonText: 'Yes',
                },
              );
            },
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.browse,
        name: MoreRoutePath.browse,
        builder: (context, state) {
          return BrowseScreen.create(
            locator: locator,
            onTapSources: () => context.push(MoreRoutePath.sources),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.sources,
        name: MoreRoutePath.sources,
        builder: (context, state) {
          return SourceListScreen.create(
            locator: locator,
            onTapEdit: (id) {
              context.push(
                Uri(
                  path: MoreRoutePath.sourceEditor,
                  queryParameters: {'id': id},
                ).toString(),
              );
            },
            onTapAdd: () => context.push(MoreRoutePath.sourceAdd),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.sourceAdd,
        name: MoreRoutePath.sourceAdd,
        builder: (context, state) {
          return AddSourceScreen.create(
            locator: locator,
            onAdded: () => context.pop(),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.sourceEditor,
        name: MoreRoutePath.sourceEditor,
        builder: (context, state) {
          final params = state.uri.queryParameters;
          return SourceEditorScreen.create(
            locator: locator,
            id: params['id'] ?? '',
            function: params['function'],
            url: params['url'],
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.queue,
        name: MoreRoutePath.queue,
        builder: (context, state) {
          return QueueScreen(
            listenJobUseCase: locator(),
            cancelJobUseCase: locator(),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.general,
        name: MoreRoutePath.general,
        builder: (context, state) {
          return GeneralScreen.create(
            locator: locator,
            onTapLanguageMenu: (value) {
              // Carry the selected value in the URL (not just `extra`) so
              // the picker keeps its selection when the route is rebuilt
              // from a URL where `extra` is lost (#130).
              final location =
                  value.let(
                    (e) => Uri(
                      path: MoreRoutePath.languagePicker,
                      queryParameters: {'selected': e.name},
                    ).toString(),
                  ) ?? MoreRoutePath.languagePicker;
              return context.push(location, extra: value);
            },
            onTapCountryMenu: (value) {
              final location =
                  value.let(
                    (e) => Uri(
                      path: MoreRoutePath.countryPicker,
                      queryParameters: {'selected': e.name},
                    ).toString(),
                  ) ?? MoreRoutePath.countryPicker;
              return context.push(location, extra: value);
            },
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.library,
        name: MoreRoutePath.library,
        builder: (context, state) => LibraryScreen.create(locator: locator),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.reader,
        name: MoreRoutePath.reader,
        builder: (context, state) => ReaderScreen.create(locator: locator),
      ),
      if (AppLock.isSupported)
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: MoreRoutePath.security,
          name: MoreRoutePath.security,
          builder: (context, state) => SecurityScreen.create(locator: locator),
        ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.statistic,
        name: MoreRoutePath.statistic,
        builder: (context, state) => StatisticScreen.create(locator: locator),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.tracking,
        name: MoreRoutePath.tracking,
        builder: (context, state) => TrackingScreen.create(locator: locator),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.setting,
        name: MoreRoutePath.setting,
        builder: (context, state) {
          return SettingScreen.create(
            locator: locator,
            onTapAdvancedMenu: () => context.push(MoreRoutePath.advanced),
            onTapAppearanceMenu: () => context.push(MoreRoutePath.appearance),
            onTapGeneralMenu: () => context.push(MoreRoutePath.general),
            onTapAboutMenu: () => context.push(MoreRoutePath.aboutUs),
            onTapSecurityMenu: () => context.push(MoreRoutePath.security),
            onTapTrackingMenu: () => context.push(MoreRoutePath.tracking),
            onTapBrowseMenu: () => context.push(MoreRoutePath.browse),
            onTapLibraryMenu: () => context.push(MoreRoutePath.library),
            onTapDataStorageMenu: () => context.push(MoreRoutePath.dataStorage),
            onTapReaderMenu: () => context.push(MoreRoutePath.reader),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.languagePicker,
        name: MoreRoutePath.languagePicker,
        pageBuilder: (context, state) {
          // `extra` is null on a rebuilt-from-URL route — fall back to the
          // query-encoded selection (#130). Unknown names resolve to null
          // (unselected) instead of fromName's english fallback — a
          // garbage param must not silently preselect (review on #176).
          return LanguagePickerBottomSheet(
            locator: locator,
            selected:
                state.extra?.castOrNull() ??
                state.uri.queryParameters['selected']?.let(
                  Language.fromNameOrNull,
                ),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: MoreRoutePath.countryPicker,
        name: MoreRoutePath.countryPicker,
        pageBuilder: (context, state) {
          // Same null-on-unknown rule as the language picker above (review
          // on #176): a garbage `?selected=` must leave the country picker
          // unselected, not preselect indonesia via fromName's fallback.
          return CountryPickerBottomSheet(
            locator: locator,
            selected:
                state.extra?.castOrNull() ??
                state.uri.queryParameters['selected']?.let(
                  Country.fromNameOrNull,
                ),
          );
        },
      ),
    ];
  }
}
