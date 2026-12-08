import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:equatable/equatable.dart';
import 'package:ui_common/ui_common.dart';

class LibraryMangaScreenState extends Equatable {
  final bool isLoading;

  final Exception? error;

  /// Failure of the last add-by-URL attempt (invalid URL, unknown source
  /// host, or a failed fetch). Separate from [error] on purpose: [error] is
  /// rendered by the grid as a full-page state, while this one only feeds a
  /// transient snackbar.
  final Exception? addMangaError;

  final List<Manga> mangas;

  final bool isSearchActive;

  final String? mangaTitle;

  final List<SourceExternal> sources;

  final Set<String> prefetchedMangaIds;

  List<Manga> get filteredMangas {
    final title = mangaTitle;
    if (isSearchActive && title != null) {
      // Both sides lowercase: the query kept its case, so any uppercase
      // character in it matched nothing (#221).
      final query = title.toLowerCase();
      return mangas
          .where((manga) => manga.title?.toLowerCase().contains(query) == true)
          .toList();
    }
    return mangas;
  }

  const LibraryMangaScreenState({
    this.isLoading = false,
    this.error,
    this.addMangaError,
    this.mangas = const [],
    this.sources = const [],
    this.prefetchedMangaIds = const {},
    this.isSearchActive = false,
    this.mangaTitle,
  });

  @override
  List<Object?> get props {
    return [
      isLoading,
      error,
      addMangaError,
      mangas,
      isSearchActive,
      mangaTitle,
      sources,
      prefetchedMangaIds,
    ];
  }

  LibraryMangaScreenState copyWith({
    bool? isLoading,
    ValueGetter<Exception?>? error,
    ValueGetter<Exception?>? addMangaError,
    List<Manga>? mangas,
    Set<String>? prefetchedMangaIds,
    List<SourceExternal>? sources,
    bool? isSearchActive,
    ValueGetter<String?>? mangaTitle,
  }) {
    return LibraryMangaScreenState(
      isLoading: isLoading ?? this.isLoading,
      mangas: mangas ?? this.mangas,
      sources: sources ?? this.sources,
      error: error != null ? error() : this.error,
      addMangaError: addMangaError != null
          ? addMangaError()
          : this.addMangaError,
      isSearchActive: isSearchActive ?? this.isSearchActive,
      // ValueGetter sentinel so callers can reset the title to null — a plain
      // String? parameter cannot (issue #124).
      mangaTitle: mangaTitle != null ? mangaTitle() : this.mangaTitle,
      prefetchedMangaIds: prefetchedMangaIds ?? this.prefetchedMangaIds,
    );
  }
}
