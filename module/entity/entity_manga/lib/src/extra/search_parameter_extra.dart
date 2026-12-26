import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

import '../tag.dart';

/// Route `extra` of the search filter sheet: the current [parameter], the
/// genres to choose from and the [filters] of the source (null: every option).
class SearchParameterExtra {
  final SearchMangaParameter? parameter;

  final List<Tag> tags;

  final SourceFilters? filters;

  const SearchParameterExtra({
    this.tags = const [],
    this.parameter,
    this.filters,
  });

  SearchParameterExtra copyWith({
    SearchMangaParameter? parameter,
    List<Tag>? tags,
    SourceFilters? filters,
  }) {
    return SearchParameterExtra(
      parameter: parameter ?? this.parameter,
      tags: tags ?? this.tags,
      filters: filters ?? this.filters,
    );
  }
}
