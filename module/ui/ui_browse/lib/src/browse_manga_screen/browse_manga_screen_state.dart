import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:equatable/equatable.dart';
import 'package:ui_common/ui_common.dart';

import '../util/library_failure.dart';

class BrowseMangaScreenState extends Equatable {
  final bool isLoading;

  final Exception? error;

  final List<Manga> mangas;

  final SourceExternal? source;

  final bool hasNextPage;

  final bool isPagingNextPage;

  final bool isSearchActive;

  final SearchMangaParameter parameter;

  final List<Tag> tags;

  final Set<String> prefetchedMangaIds;

  final Set<String> libraryMangaIds;

  /// Manga ids whose library toggle is currently executing (issue #127).
  /// While an id is in here a repeat tap must be a no-op: the toggle
  /// branches on a snapshot of [libraryMangaIds], so two in-flight toggles
  /// for the same manga double-execute (add twice, or add then remove).
  final Set<String> pendingLibraryMangaIds;

  /// The last library change that failed; the screen shows it once. Null again
  /// when the next change starts.
  final LibraryFailure? libraryFailure;

  bool get isFavoriteActive {
    return parameter.orders?.containsKey(SearchOrders.rating) == true;
  }

  bool get isUpdatedActive {
    return parameter.orders?.containsKey(SearchOrders.updatedAt) == true;
  }

  /// Whether the source can sort by [order]; true for a source without
  /// declared filters (issue #325).
  bool supportsOrder(SearchOrders order) {
    return source?.filters?.orders.contains(order) ?? true;
  }

  /// Whether a filter is set. For a source with declared filters, only the
  /// genres and statuses that it supports count.
  bool get isFilterActive {
    final filters = source?.filters;
    if (filters != null) {
      if (!filters.withTitle && parameter.title?.isNotEmpty == true) {
        return false;
      }
      return [
        filters.genres != null && parameter.includedTags?.isNotEmpty == true,
        filters.excludeGenres && parameter.excludedTags?.isNotEmpty == true,
        parameter.status?.any(filters.status.contains) == true,
      ].contains(true);
    }

    return [
      parameter.updatedAtSince?.isNotEmpty == true,
      parameter.includes?.isNotEmpty == true,
      parameter.contentRating?.isNotEmpty == true,
      parameter.originalLanguage?.isNotEmpty == true,
      parameter.excludedOriginalLanguages?.isNotEmpty == true,
      parameter.createdAtSince?.isNotEmpty == true,
      parameter.authors?.isNotEmpty == true,
      parameter.artists?.isNotEmpty == true,
      parameter.year != null,
      parameter.includedTags?.isNotEmpty == true,
      parameter.excludedTags?.isNotEmpty == true,
      parameter.status?.isNotEmpty == true,
      parameter.availableTranslatedLanguage?.isNotEmpty == true,
      parameter.publicationDemographic?.isNotEmpty == true,
      parameter.group?.isNotEmpty == true,
    ].contains(true);
  }

  const BrowseMangaScreenState({
    this.isLoading = false,
    this.hasNextPage = false,
    this.isPagingNextPage = false,
    this.isSearchActive = false,
    this.error,
    this.source,
    this.mangas = const [],
    this.libraryMangaIds = const {},
    this.parameter = const SearchMangaParameter(),
    this.prefetchedMangaIds = const {},
    this.pendingLibraryMangaIds = const {},
    this.libraryFailure,
    this.tags = const [],
  });

  @override
  List<Object?> get props {
    return [
      isLoading,
      hasNextPage,
      isPagingNextPage,
      error,
      source,
      mangas,
      parameter,
      isSearchActive,
      libraryMangaIds,
      prefetchedMangaIds,
      pendingLibraryMangaIds,
      libraryFailure,
      tags,
    ];
  }

  BrowseMangaScreenState copyWith({
    bool? isLoading,
    bool? hasNextPage,
    bool? isPagingNextPage,
    bool? isSearchActive,
    ValueGetter<Exception?>? error,
    SourceExternal? source,
    List<Manga>? mangas,
    Set<String>? libraryMangaIds,
    SearchMangaParameter? parameter,
    Set<String>? prefetchedMangaIds,
    Set<String>? pendingLibraryMangaIds,
    ValueGetter<LibraryFailure?>? libraryFailure,
    List<Tag>? tags,
  }) {
    return BrowseMangaScreenState(
      isLoading: isLoading ?? this.isLoading,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      isPagingNextPage: isPagingNextPage ?? this.isPagingNextPage,
      isSearchActive: isSearchActive ?? this.isSearchActive,
      mangas: mangas ?? this.mangas,
      libraryMangaIds: libraryMangaIds ?? this.libraryMangaIds,
      pendingLibraryMangaIds:
          pendingLibraryMangaIds ?? this.pendingLibraryMangaIds,
      libraryFailure:
          libraryFailure != null ? libraryFailure() : this.libraryFailure,
      error: error != null ? error() : this.error,
      source: source ?? this.source,
      parameter: parameter ?? this.parameter,
      prefetchedMangaIds: prefetchedMangaIds ?? this.prefetchedMangaIds,
      tags: tags ?? this.tags,
    );
  }
}
