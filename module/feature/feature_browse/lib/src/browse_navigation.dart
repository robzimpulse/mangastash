// BrowseNavigation: opens the browse, detail and reader routes from any
// feature. A manga or chapter can come without an id or a source; go_router
// asserts on a missing path parameter, so the helpers show a snackbar and stay
// on the page (issue #268).
//
// Usage: `context.pushMangaDetail(source: manga.source, mangaId: manga.id)`.
import 'package:core_route/core_route.dart';
import 'package:feature_common/feature_common.dart';

import 'route_path.dart';

/// Push helpers for the browse routes; see the file comment.
extension BrowseNavigation on BuildContext {
  /// Opens the detail screen of a manga; returns the result of the route.
  Future<T?> pushMangaDetail<T>({String? source, String? mangaId}) {
    return _pushPath(BrowseRoutePath.mangaDetail, {
      BrowsePathParam.source: source,
      BrowsePathParam.mangaId: mangaId,
    });
  }

  /// Opens the reader on a chapter; returns the result of the route.
  Future<T?> pushChapterDetail<T>({
    String? source,
    String? mangaId,
    String? chapterId,
  }) {
    return _pushPath(BrowseRoutePath.chapterDetail, {
      BrowsePathParam.source: source,
      BrowsePathParam.mangaId: mangaId,
      BrowsePathParam.chapterId: chapterId,
    });
  }

  /// Opens the manga list of a source, filtered by [tagId] when it is given;
  /// returns the result of the route.
  Future<T?> pushBrowseManga<T>({String? source, String? tagId}) {
    return _pushPath(
      BrowseRoutePath.browseManga,
      {BrowsePathParam.source: source},
      query: {if (tagId != null) BrowseQueryParam.tagId: tagId},
    );
  }

  Future<T?> _pushPath<T>(
    String name,
    Map<String, String?> path, {
    Map<String, String> query = const {},
  }) async {
    final parameters = <String, String>{};
    for (final MapEntry(:key, :value) in path.entries) {
      if (value == null || value.isEmpty) {
        showSnackBar(message: 'This item cannot be opened');
        return null;
      }
      parameters[key] = value;
    }
    return pushNamed<T>(
      name,
      pathParameters: parameters,
      queryParameters: query,
    );
  }
}
