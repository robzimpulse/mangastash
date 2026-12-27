import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:equatable/equatable.dart';
import 'package:ui_common/ui_common.dart';

import '../util/library_failure.dart';

class LibraryMangaScreenState extends Equatable {
  final bool isLoading;

  final Exception? error;

  /// Failure of the last add-by-URL attempt (invalid URL, unknown source
  /// host, or a failed fetch). Separate from [error] on purpose: [error] is
  /// rendered by the grid as a full-page state, while this one only feeds a
  /// transient snackbar.
  final Exception? addMangaError;

  /// The last library change that failed; the screen shows it once. Null again
  /// when the next change starts.
  final LibraryFailure? libraryFailure;

  final List<Manga> mangas;

  final bool isSearchActive;

  final String? mangaTitle;

  final List<SourceExternal> sources;

  final Set<String> prefetchedMangaIds;

  /// True while the app setting Downloaded Only is on (#329).
  final bool isDownloadedOnly;

  /// Titles with a downloaded chapter; null until they are loaded, and while
  /// [isDownloadedOnly] is false.
  final Set<String>? downloadedMangaIds;

  /// True while the titles to show are not known yet: the screen must not say
  /// that there are none.
  bool get isLoadingDownloads => isDownloadedOnly && downloadedMangaIds == null;

  /// The titles of the library that the Downloaded Only setting lets through.
  List<Manga> get _visibleMangas {
    if (!isDownloadedOnly) return mangas;
    final ids = downloadedMangaIds ?? const {};
    return mangas.where((manga) => ids.contains(manga.id)).toList();
  }

  /// True when Downloaded Only is the reason for an empty library.
  bool get hasNoDownloads => isDownloadedOnly && _visibleMangas.isEmpty;

  List<Manga> get filteredMangas {
    final mangas = _visibleMangas;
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
    this.libraryFailure,
    this.mangas = const [],
    this.sources = const [],
    this.prefetchedMangaIds = const {},
    this.isSearchActive = false,
    this.mangaTitle,
    this.isDownloadedOnly = false,
    this.downloadedMangaIds,
  });

  @override
  List<Object?> get props {
    return [
      isLoading,
      error,
      addMangaError,
      libraryFailure,
      mangas,
      isSearchActive,
      mangaTitle,
      sources,
      prefetchedMangaIds,
      isDownloadedOnly,
      downloadedMangaIds,
    ];
  }

  LibraryMangaScreenState copyWith({
    bool? isLoading,
    ValueGetter<Exception?>? error,
    ValueGetter<Exception?>? addMangaError,
    ValueGetter<LibraryFailure?>? libraryFailure,
    List<Manga>? mangas,
    Set<String>? prefetchedMangaIds,
    List<SourceExternal>? sources,
    bool? isSearchActive,
    ValueGetter<String?>? mangaTitle,
    bool? isDownloadedOnly,
    ValueGetter<Set<String>?>? downloadedMangaIds,
  }) {
    return LibraryMangaScreenState(
      isLoading: isLoading ?? this.isLoading,
      mangas: mangas ?? this.mangas,
      sources: sources ?? this.sources,
      error: error != null ? error() : this.error,
      addMangaError: addMangaError != null
          ? addMangaError()
          : this.addMangaError,
      libraryFailure:
          libraryFailure != null ? libraryFailure() : this.libraryFailure,
      isSearchActive: isSearchActive ?? this.isSearchActive,
      // ValueGetter sentinel so callers can reset the title to null — a plain
      // String? parameter cannot (issue #124).
      mangaTitle: mangaTitle != null ? mangaTitle() : this.mangaTitle,
      prefetchedMangaIds: prefetchedMangaIds ?? this.prefetchedMangaIds,
      isDownloadedOnly: isDownloadedOnly ?? this.isDownloadedOnly,
      downloadedMangaIds: downloadedMangaIds != null
          ? downloadedMangaIds()
          : this.downloadedMangaIds,
    );
  }
}
