import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

import 'search_chapter_use_case.dart';

class GetAllChapterUseCase {
  static const int maxPages = 10;

  final SearchChapterUseCase _searchChapterUseCase;
  final LogBox _logBox;

  GetAllChapterUseCase({
    required this._searchChapterUseCase,
    required this._logBox,
  });

  /// Returns the chapters of [mangaId], page by page. Throws the page error
  /// when the first page fails (issue #265); a later failed page ends the
  /// loop and the chapters collected so far are returned.
  Future<List<Chapter>> execute({
    required SourceExternal source,
    required String mangaId,
    SearchChapterParameter? parameter,
    bool useCache = true,
  }) async {
    var param = parameter.or(
      const SearchChapterParameter(offset: 0, page: 1, limit: 500),
    );

    // Honor the caller's useCache for every source (issue #220): a refresh
    // or prefetch (useCache: false) must actually refetch. Only MangaDex
    // paginates — scraped sources return everything on page 1 — so an
    // uncached pass costs a single request.
    final fetchCache = useCache;

    final chapters = <Chapter>[];
    var fetchedPages = 0;

    while (true) {
      final result = await _searchChapterUseCase.execute(
        parameter: SourceSearchChapterParameter(
          source: source.name,
          parameter: param,
          mangaId: mangaId,
        ),
        useCache: fetchCache,
      );

      if (result is! Success<Pagination<Chapter>>) {
        // The page error is already mapped by SearchChapterUseCase; dropping
        // it here must at least be visible — otherwise a truncated list
        // looks complete and nothing ever retries (review on #182).
        _logBox.log(
          'Get all chapters stopped early on a failed page',
          extra: {
            'source': source.name,
            'mangaId': mangaId,
            'fetchedPages': fetchedPages,
            'error': result is Error<Pagination<Chapter>> ? result.error : result,
          },
          name: runtimeType.toString(),
        );
        if (fetchedPages == 0 && result is Error<Pagination<Chapter>>) {
          throw result.error;
        }
        break;
      }

      chapters.addAll([...?result.data.data]);
      fetchedPages++;

      if (result.data.hasNextPage != true) break;

      if (fetchedPages >= maxPages) {
        _logBox.log(
          'Get all chapters stopped after $maxPages pages',
          extra: {
            'source': source.name,
            'mangaId': mangaId,
            'fetchedPages': fetchedPages,
          },
          name: runtimeType.toString(),
        );
        break;
      }

      param = param.copyWith(
        offset: param.offset + param.limit,
        page: param.page + 1,
        limit: param.limit,
      );
    }

    return chapters;
  }
}
