import 'package:equatable/equatable.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

/// How many genres a source can filter on at once.
enum SourceGenreChoice { one, many }

/// The search filters a source supports, from the optional `filters` key of
/// the script header (see [SourceScript]). The default value supports nothing.
///
/// Read it from `SourceExternal.filters`; null there means the source declares
/// no filters, and the app then shows every option.
class SourceFilters extends Equatable {
  const SourceFilters({
    this.orders = const {},
    this.bothDirections = false,
    this.status = const {},
    this.genres,
    this.genreModes = false,
    this.excludeGenres = false,
    this.withTitle = false,
  });

  /// Sort orders the source supports.
  final Set<SearchOrders> orders;

  /// Whether the source sorts in both directions.
  final bool bothDirections;

  /// Publication statuses the source can filter on.
  final Set<MangaStatus> status;

  /// Genre filter of the source; null: no genre filter.
  final SourceGenreChoice? genres;

  /// Whether the source supports the AND/OR genre modes.
  final bool genreModes;

  /// Whether the source can exclude genres.
  final bool excludeGenres;

  /// Whether the filters also work together with a title search.
  final bool withTitle;

  @override
  List<Object?> get props => [
    orders,
    bothDirections,
    status,
    genres,
    genreModes,
    excludeGenres,
    withTitle,
  ];
}
