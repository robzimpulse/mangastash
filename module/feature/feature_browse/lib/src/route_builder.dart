// BrowseRouteBuilder: GoRoutes of the Browse tab (source list, browse, manga
// detail, reader, search) and their sheets. Aggregated in lib/main_route.dart.
// Each screen's `onTapFixSource` ("Fix source" on a scripted-source failure,
// issue #115) is answered by [_openSourceEditor], which resolves the source
// to its script id and pushes the editor route owned by feature_more.
import 'package:core_environment/core_environment.dart';
import 'package:core_route/core_route.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
// context.showSnackBar (via feature_common's ui_common re-export) answers the
// "Fix source" fallback below (review on #194): the source can disappear
// between the error and the tap.
import 'package:feature_common/feature_common.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_browse/ui_browse.dart';

import 'chapter_config_query.dart';
import 'fix_source_location.dart';
import 'route_path.dart';

class BrowseRouteBuilder extends BaseRouteBuilder {
  /// Opens the source editor for [target]; explains itself when the source
  /// has no editable script anymore (deleted or renamed between the error
  /// and the tap — [fixSourceLocation] returns null for unknown names).
  void _openSourceEditor(BuildContext context, FixSourceTarget target) {
    final location = fixSourceLocation(target);
    if (location != null) {
      context.push(location);
    } else {
      context.showSnackBar(message: 'Source no longer available');
    }
  }

  @override
  GoRoute root({
    required ServiceLocator locator,
    ValueGetter<List<NavigatorObserver>>? observers,
  }) {
    return GoRoute(
      path: BrowseRoutePath.browse,
      name: BrowseRoutePath.browse,
      pageBuilder: (context, state) {
        return NoTransitionPage(
          name: BrowseRoutePath.browse,
          child: BrowseSourceScreen.create(
            locator: locator,
            onTapSearchManga: () {
              context.push(BrowseRoutePath.searchManga);
            },
            onTapSource: (source) {
              context.pushNamed(
                BrowseRoutePath.browseManga,
                pathParameters: {BrowsePathParam.source: source.name},
              );
            },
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
        path: BrowseRoutePath.browseManga,
        name: BrowseRoutePath.browseManga,
        builder: (context, state) {
          final params = state.pathParameters;
          final queries = state.uri.queryParameters;
          final source = params[BrowsePathParam.source];
          final tagId = queries[BrowseQueryParam.tagId];

          return BrowseMangaScreen.create(
            locator: locator,
            source: source,
            tagId: tagId,
            onTapManga: (manga, param) {
              final mangaId = manga.id;
              return context.pushNamed(
                BrowseRoutePath.mangaDetail,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                  if (mangaId != null) BrowsePathParam.mangaId: mangaId,
                },
              );
            },
            onTapMangaMenu: (isOnLibrary) {
              return context.pushNamed(
                CommonRoutePath.mangaMenu,
                queryParameters: {
                  CommonQueryParam.isOnLibrary: isOnLibrary.toString(),
                },
              );
            },
            onTapFilter: (param, tags) {
              return context.push(
                BrowseRoutePath.searchParam,
                extra: SearchParameterExtra(tags: tags, parameter: param),
              );
            },
            onTapFixSource: (target) => _openSourceEditor(context, target),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: BrowseRoutePath.mangaDetail,
        name: BrowseRoutePath.mangaDetail,
        builder: (context, state) {
          final params = state.pathParameters;
          final source = params[BrowsePathParam.source];
          final mangaId = params[BrowsePathParam.mangaId];

          return MangaDetailScreen.create(
            locator: locator,
            source: source,
            mangaId: mangaId,
            onTapChapter: (chapter) {
              final chapterId = chapter.id;
              context.pushNamed(
                BrowseRoutePath.chapterDetail,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                  if (mangaId != null) BrowsePathParam.mangaId: mangaId,
                  if (chapterId != null) BrowsePathParam.chapterId: chapterId,
                },
              );
            },
            onTapSort: (config) {
              // Encode the config into the URL as well as `extra` so the
              // sheet keeps its config when rebuilt from a URL (deep link,
              // restoration) where `extra` is lost (#130).
              final location = config.let(
                (e) => chapterConfigLocation(BrowseRoutePath.chapterConfig, e),
              );
              return context.push<ChapterConfig>(
                location ?? BrowseRoutePath.chapterConfig,
                extra: config,
              );
            },
            onTapManga: (manga) {
              final mangaId = manga.id;
              context.pushNamed(
                BrowseRoutePath.mangaDetail,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                  if (mangaId != null) BrowsePathParam.mangaId: mangaId,
                },
              );
            },
            onTapTag: (tag) {
              final tagId = tag.id;
              context.pushNamed(
                BrowseRoutePath.browseManga,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                },
                queryParameters: {
                  if (tagId != null) BrowseQueryParam.tagId: tagId,
                },
              );
            },
            onMangaMenu: (manga, isOnLibrary) {
              return context.pushNamed<MangaMenu>(
                CommonRoutePath.mangaMenu,
                queryParameters: {
                  CommonQueryParam.isOnLibrary: isOnLibrary.toString(),
                },
              );
            },
            onTapFixSource: (target) => _openSourceEditor(context, target),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: BrowseRoutePath.chapterDetail,
        name: BrowseRoutePath.chapterDetail,
        builder: (context, state) {
          final params = state.pathParameters;
          final source = params[BrowsePathParam.source];
          final mangaId = params[BrowsePathParam.mangaId];
          final chapterId = params[BrowsePathParam.chapterId];

          return MangaReaderScreen.create(
            locator: locator,
            source: source,
            mangaId: mangaId,
            chapterId: chapterId,
            onTapShortcut: (chapterId) {
              return context.pushReplacementNamed(
                BrowseRoutePath.chapterDetail,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                  if (mangaId != null) BrowsePathParam.mangaId: mangaId,
                  BrowsePathParam.chapterId: chapterId,
                },
              );
            },
            onTapImageMenu: () => context.push(CommonRoutePath.imageMenu),
            onTapFixSource: (target) => _openSourceEditor(context, target),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: BrowseRoutePath.chapterConfig,
        name: BrowseRoutePath.chapterConfig,
        pageBuilder: (context, state) {
          // `extra` is null when the route is rebuilt from a URL (deep
          // link, restoration) — fall back to the query-encoded config
          // (#130).
          return MangaMiscBottomSheetRoute(
            locator: locator,
            config:
                state.extra.castOrNull() ??
                chapterConfigFromQueryParameters(state.uri.queryParameters),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: BrowseRoutePath.searchParam,
        name: BrowseRoutePath.searchParam,
        pageBuilder: (context, state) {
          // On a rebuilt-from-URL route `extra` is null and the sheet used
          // to open empty with no original parameter (#130) — fall back to
          // the globally persisted search parameter instead.
          final extra =
              state.extra.castOrNull() ??
              SearchParameterExtra(
                parameter:
                    locator<ListenSearchParameterUseCase>()
                        .searchParameterState
                        .valueOrNull,
              );
          return MangaSearchParamConfiguratorBottomSheet(
            locator: locator,
            extra: extra,
          );
        },
      ),
      GoRoute(
        path: BrowseRoutePath.searchManga,
        name: BrowseRoutePath.searchManga,
        builder: (context, state) {
          return SearchMangaScreen.create(
            locator: locator,
            onTapBrowseSources: () {
              // `go`, not `push`: BrowseRoutePath.browse is a
              // StatefulShellBranch root, not a top-level route — go_router
              // 17 fails a Navigator key-reservation assertion on push and
              // renders a blank page (verified by a runtime probe,
              // 2026-12-01; issue #221).
              context.go(BrowseRoutePath.browse);
            },
            onTapFilter: (param) {
              return context.push(
                BrowseRoutePath.searchParam,
                extra: SearchParameterExtra(parameter: param),
              );
            },
            onTapManga: (manga, parameter) {
              final mangaId = manga.id;
              final source = manga.source;
              context.pushNamed(
                BrowseRoutePath.mangaDetail,
                pathParameters: {
                  if (source != null) BrowsePathParam.source: source,
                  if (mangaId != null) BrowsePathParam.mangaId: mangaId,
                },
              );
            },
            onTapMangaMenu: (isOnLibrary) {
              return context.pushNamed(
                CommonRoutePath.mangaMenu,
                queryParameters: {
                  CommonQueryParam.isOnLibrary: isOnLibrary.toString(),
                },
              );
            },
            onTapFixSource: (target) => _openSourceEditor(context, target),
          );
        },
      ),
    ];
  }
}
