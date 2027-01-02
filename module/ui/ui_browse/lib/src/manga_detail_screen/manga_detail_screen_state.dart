import 'package:core_environment/core_environment.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:equatable/equatable.dart';
import 'package:ui_common/ui_common.dart';

import '../util/library_failure.dart';

class MangaDetailScreenState extends Equatable with SortChaptersMixin {
  final bool isLoadingManga;
  final Exception? errorManga;
  final String? mangaId;
  final Manga? manga;
  final SourceExternal? source;

  final bool isLoadingChapters;
  final Exception? errorChapters;
  final List<Chapter> chapters;
  final int? totalChapter;
  final String? sourceUrlChapter;
  final bool hasNextPageChapter;
  final bool isPagingNextPageChapter;

  /// True while [chapters] are the stored ones, because the source could not be
  /// reached (issue #385). [errorChapters] then has the reason.
  final bool showsStoredChapters;
  final ChapterConfig config;
  final SearchChapterParameter chapterParameter;

  final bool isLoadingSimilarManga;
  final Exception? errorSimilarManga;
  final bool hasNextPageSimilarManga;
  final bool isPagingNextPageSimilarManga;
  final List<Manga> similarManga;
  final String? sourceUrlSimilarManga;
  final SearchMangaParameter? similarMangaParameter;

  final Set<String> libraryMangaIds;
  final Set<String> prefetchedChapterIds;
  final Set<String> downloadingChapterIds;
  final Set<String> prefetchedMangaIds;
  final Map<String, Chapter> histories;

  /// The chapters whose pages are all in the image storage, from the database.
  /// Null until they are loaded.
  final List<Chapter>? downloadedChapters;

  Set<String> get downloadedChapterIds {
    return {for (final chapter in downloadedChapters ?? <Chapter>[]) ?chapter.id};
  }

  /// True while the list shows only downloaded chapters. It then comes from
  /// [downloadedChapters] and needs no connection (#329).
  bool get showsDownloads => config.downloaded == true;

  /// Manga ids whose library toggle is currently executing (issue #127) —
  /// a repeat tap for an id in here must be a no-op (see
  /// BrowseMangaScreenState.pendingLibraryMangaIds).
  final Set<String> pendingLibraryMangaIds;

  /// The last library change that failed; the screen shows it once. Null again
  /// when the next change starts.
  final LibraryFailure? libraryFailure;

  /// True while one bulk run holds the chapter list — the app bar's prefetch
  /// all (MangaDetailScreenCubit.prefetch), this screen's Download
  /// (download), or the similar-manga long press's Download (downloadManga).
  /// Set for the whole await of the chapter fetch plus its enqueue loop, so it
  /// also serialises those three against each other: re-taps during that window
  /// are no-ops, and the app bar's prefetch button renders disabled while it is
  /// set (#127, #119).
  final bool isPrefetchingAll;

  bool get isOnLibrary => libraryMangaIds.contains(mangaId);

  /// Issue #206: the host this manga's source moved away from, or null when
  /// the manga is not frozen. Re-resolved through the `Sources` facade (like
  /// tile icons), so a saved source edit answers immediately and putting the
  /// old host back into the script's `hosts` clears the mark without a
  /// restart.
  String? get movedHost =>
      source?.name.let(Sources.fromName)?.movedHostOf(manga?.webUrl);

  /// The sort order of [config], as the chapter requests need it.
  Map<ChapterOrders, OrderDirections> get chapterOrders {
    final option = switch (config.sortOption) {
      ChapterSortOptionEnum.chapterNumber => ChapterOrders.chapter,
      ChapterSortOptionEnum.uploadDate => ChapterOrders.readableAt,
    };

    final direction = switch (config.sortOrder) {
      ChapterSortOrderEnum.asc => OrderDirections.ascending,
      ChapterSortOrderEnum.desc => OrderDirections.descending,
    };

    return {option: direction};
  }

  List<Chapter> get filtered {
    final List<Chapter> result = [];
    final downloadedChapterIds = this.downloadedChapterIds;
    final candidates = showsDownloads
        ? sortChapters(
            chapters: downloadedChapters ?? const [],
            // Not the orders of `chapterParameter`: they are set only after the
            // title details have loaded.
            parameter: SearchChapterParameter(orders: chapterOrders),
          )
        : chapters;

    for (final chapter in candidates) {
      final history = histories[chapter.id];
      final data = history ?? chapter;

      final criteria = [
        if (config.unread == null)
          // filter chapter that has been read
          data.lastReadAt != null
        else if (config.unread == true)
          // filter chapter that as been unread
          data.lastReadAt == null
        else if (config.unread == false)
          // ignore filter unread
          true,

        if (config.downloaded == null)
          // filter chapter that hasn't been downloaded
          !downloadedChapterIds.contains(data.id)
        else if (config.downloaded == true)
          // filter chapter that has been downloaded
          downloadedChapterIds.contains(data.id)
        else if (config.downloaded == false)
          // ignore filter downloaded
          true,
      ];

      if (criteria.every((e) => e)) {
        result.add(data.copyWith(lastReadAt: history?.lastReadAt));
      }
    }

    return result;
  }

  const MangaDetailScreenState({
    this.isLoadingManga = false,
    this.isLoadingChapters = false,
    this.totalChapter,
    this.errorManga,
    this.errorChapters,
    this.mangaId,
    this.manga,
    this.chapters = const [],
    this.source,
    this.config = const ChapterConfig(),
    this.libraryMangaIds = const {},
    this.prefetchedChapterIds = const {},
    this.downloadingChapterIds = const {},
    this.prefetchedMangaIds = const {},
    this.chapterParameter = const SearchChapterParameter(),
    this.hasNextPageChapter = false,
    this.isPagingNextPageChapter = false,
    this.showsStoredChapters = false,
    this.sourceUrlChapter,
    this.histories = const {},
    this.errorSimilarManga,
    this.isLoadingSimilarManga = false,
    this.hasNextPageSimilarManga = false,
    this.isPagingNextPageSimilarManga = false,
    this.similarManga = const [],
    this.sourceUrlSimilarManga,
    this.similarMangaParameter,
    this.downloadedChapters,
    this.pendingLibraryMangaIds = const {},
    this.libraryFailure,
    this.isPrefetchingAll = false,
  });

  @override
  List<Object?> get props => [
    isLoadingManga,
    isLoadingChapters,
    errorManga,
    errorChapters,
    mangaId,
    manga,
    chapters,
    source,
    config,
    libraryMangaIds,
    chapterParameter,
    hasNextPageChapter,
    isPagingNextPageChapter,
    showsStoredChapters,
    sourceUrlChapter,
    prefetchedChapterIds,
    downloadingChapterIds,
    prefetchedMangaIds,
    histories,
    totalChapter,
    errorSimilarManga,
    isLoadingSimilarManga,
    hasNextPageSimilarManga,
    isPagingNextPageSimilarManga,
    similarManga,
    sourceUrlSimilarManga,
    similarMangaParameter,
    downloadedChapters,
    pendingLibraryMangaIds,
    libraryFailure,
    isPrefetchingAll,
  ];

  MangaDetailScreenState copyWith({
    bool? isLoadingManga,
    bool? isLoadingChapters,
    ValueGetter<Exception?>? errorChapters,
    ValueGetter<Exception?>? errorManga,
    String? mangaId,
    Manga? manga,
    List<Chapter>? chapters,
    String? sourceId,
    SourceExternal? source,
    ChapterConfig? config,
    Set<String>? libraryMangaIds,
    Set<String>? prefetchedChapterIds,
    Set<String>? downloadingChapterIds,
    Set<String>? prefetchedMangaIds,
    SearchChapterParameter? chapterParameter,
    bool? hasNextPageChapter,
    bool? isPagingNextPageChapter,
    bool? showsStoredChapters,
    ValueGetter<String?>? sourceUrlChapter,
    Map<String, Chapter>? histories,
    int? totalChapter,
    ValueGetter<Exception?>? errorSimilarManga,
    bool? isLoadingSimilarManga,
    bool? hasNextPageSimilarManga,
    bool? isPagingNextPageSimilarManga,
    List<Manga>? similarManga,
    ValueGetter<String?>? sourceUrlSimilarManga,
    SearchMangaParameter? similarMangaParameter,
    List<Chapter>? downloadedChapters,
    Set<String>? pendingLibraryMangaIds,
    ValueGetter<LibraryFailure?>? libraryFailure,
    bool? isPrefetchingAll,
  }) {
    return MangaDetailScreenState(
      config: config ?? this.config,
      isLoadingChapters: isLoadingChapters ?? this.isLoadingChapters,
      isLoadingManga: isLoadingManga ?? this.isLoadingManga,
      errorChapters:
          errorChapters != null ? errorChapters() : this.errorChapters,
      errorManga: errorManga != null ? errorManga() : this.errorManga,
      mangaId: mangaId ?? this.mangaId,
      manga: manga ?? this.manga,
      chapters: chapters ?? this.chapters,
      source: source ?? this.source,
      libraryMangaIds: libraryMangaIds ?? this.libraryMangaIds,
      chapterParameter: chapterParameter ?? this.chapterParameter,
      hasNextPageChapter: hasNextPageChapter ?? this.hasNextPageChapter,
      isPagingNextPageChapter:
          isPagingNextPageChapter ?? this.isPagingNextPageChapter,
      showsStoredChapters: showsStoredChapters ?? this.showsStoredChapters,
      sourceUrlChapter:
          sourceUrlChapter != null ? sourceUrlChapter() : this.sourceUrlChapter,
      prefetchedChapterIds: prefetchedChapterIds ?? this.prefetchedChapterIds,
      downloadingChapterIds: downloadingChapterIds ?? this.downloadingChapterIds,
      prefetchedMangaIds: prefetchedMangaIds ?? this.prefetchedMangaIds,
      histories: histories ?? this.histories,
      totalChapter: totalChapter ?? this.totalChapter,
      errorSimilarManga:
          errorSimilarManga != null
              ? errorSimilarManga()
              : this.errorSimilarManga,
      isLoadingSimilarManga:
          isLoadingSimilarManga ?? this.isLoadingSimilarManga,
      hasNextPageSimilarManga:
          hasNextPageSimilarManga ?? this.hasNextPageSimilarManga,
      isPagingNextPageSimilarManga:
          isPagingNextPageSimilarManga ?? this.isPagingNextPageSimilarManga,
      similarManga: similarManga ?? this.similarManga,
      similarMangaParameter:
          similarMangaParameter ?? this.similarMangaParameter,
      sourceUrlSimilarManga:
          sourceUrlSimilarManga != null
              ? sourceUrlSimilarManga()
              : this.sourceUrlSimilarManga,
      downloadedChapters: downloadedChapters ?? this.downloadedChapters,
      pendingLibraryMangaIds:
          pendingLibraryMangaIds ?? this.pendingLibraryMangaIds,
      libraryFailure:
          libraryFailure != null ? libraryFailure() : this.libraryFailure,
      isPrefetchingAll: isPrefetchingAll ?? this.isPrefetchingAll,
    );
  }
}
