// MangaDetailScreenCubit: state of the manga detail screen (details,
// chapters, similar manga, library/prefetch) on top of the domain use
// cases. `recrawl` opens a URL in the visible webview; once it closes the
// cached script results for that URL are evicted (issue #115) and the
// screen reloads without cache.
//
// Usage: provided by MangaDetailScreen.create; call `init`, `recrawl`.
import 'dart:async';

import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:safe_bloc/safe_bloc.dart';

import '../util/library_failure.dart';
import '../util/manga_pages.dart';
import 'manga_detail_screen_state.dart';

class MangaDetailScreenCubit extends Cubit<MangaDetailScreenState>
    with AutoSubscriptionMixin {
  final GetMangaUseCase _getMangaUseCase;
  final SearchChapterUseCase _searchChapterUseCase;
  final RemoveFromLibraryUseCase _removeFromLibraryUseCase;
  final AddToLibraryUseCase _addToLibraryUseCase;
  final PrefetchMangaUseCase _prefetchMangaUseCase;
  final PrefetchChapterUseCase _prefetchChapterUseCase;
  final DownloadUseCase _downloadUseCase;
  final GetAllChapterUseCase _getAllChapterUseCase;
  final SearchMangaUseCase _searchMangaUseCase;
  final RecrawlUseCase _recrawlUseCase;
  final GetTagsUseCase _getTagsUseCase;

  // Request epochs (the same _requestSeq pattern as BrowseMangaScreenCubit,
  // issue #216): a newer init/initChapter/initSimilarManga bumps its lane's
  // token and every older response — success, error, and the finally that
  // clears the loading flag — is dropped instead of appending into the
  // reset list or clearing a newer request's spinner.
  int _mangaSeq = 0;
  int _chapterSeq = 0;
  int _similarSeq = 0;

  MangaDetailScreenCubit({
    required MangaDetailScreenState initialState,
    required this._getMangaUseCase,
    required this._searchMangaUseCase,
    required this._searchChapterUseCase,
    required this._addToLibraryUseCase,
    required this._removeFromLibraryUseCase,
    required ListenMangaFromLibraryUseCase listenMangaFromLibraryUseCase,
    required ListenPrefetchUseCase listenPrefetchUseCase,
    required this._prefetchMangaUseCase,
    required this._prefetchChapterUseCase,
    required this._downloadUseCase,
    required ListenReadHistoryUseCase listenReadHistoryUseCase,
    required ListenSearchParameterUseCase listenSearchParameterUseCase,
    required this._getAllChapterUseCase,
    required this._recrawlUseCase,
    required this._getTagsUseCase,
    required ListenDownloadedChapterUseCase listenDownloadedChapterUseCase,
  }) : super(
         initialState.copyWith(
           chapterParameter: listenSearchParameterUseCase
               .searchParameterState
               .valueOrNull
               ?.let((e) => SearchChapterParameter.from(e)),
           similarMangaParameter:
               listenSearchParameterUseCase.searchParameterState.valueOrNull,
         ),
       ) {
    addSubscription(
      listenMangaFromLibraryUseCase.libraryMangaIds.distinct().listen(
        _updateMangaLibrary,
      ),
    );
    addSubscription(
      listenPrefetchUseCase.chapterIdsStream.distinct().listen(
        _updatePrefetchChapterId,
      ),
    );
    addSubscription(
      _downloadUseCase.downloadingChapterIdsStream.distinct().listen(
        _updateDownloadingChapterIds,
      ),
    );
    addSubscription(
      listenPrefetchUseCase.mangaIdsStream.distinct().listen(
        _updatePrefetchMangaId,
      ),
    );
    addSubscription(
      listenReadHistoryUseCase.readHistoryStream.distinct().listen(
        _updateHistories,
      ),
    );
    state.mangaId.let((id) {
      addSubscription(
        listenDownloadedChapterUseCase
            .execute(mangaId: id)
            .distinct()
            .listen(_updateDownloadedChapters),
      );
    });
  }

  void _updateDownloadedChapters(List<Chapter> chapters) {
    emit(state.copyWith(downloadedChapters: chapters));
  }

  void _updateMangaLibrary(Set<String> libraryMangaIds) {
    emit(state.copyWith(libraryMangaIds: libraryMangaIds));
  }

  void _updatePrefetchChapterId(Set<String> prefetchedChapterIds) {
    emit(state.copyWith(prefetchedChapterIds: prefetchedChapterIds));
  }

  void _updateDownloadingChapterIds(Set<String> downloadingChapterIds) {
    emit(state.copyWith(downloadingChapterIds: downloadingChapterIds));
  }

  void _updatePrefetchMangaId(Set<String> prefetchedMangaIds) {
    emit(state.copyWith(prefetchedMangaIds: prefetchedMangaIds));
  }

  void _updateHistories(List<MangaChapter> histories) {
    final Map<String, Chapter> map = {};
    final data = histories.where((e) => e.manga?.id == state.mangaId);
    for (final history in data) {
      final value = history.chapter;
      final key = value?.id;
      if (key == null || value == null) continue;
      map[key] = value;
    }
    emit(state.copyWith(histories: map));
  }

  Future<void> init({bool useCache = true}) async {
    final seq = ++_mangaSeq;
    emit(state.copyWith(isLoadingManga: true, errorManga: () => null));
    try {
      await _fetchManga(useCache: useCache, seq: seq);
    } catch (e) {
      if (seq == _mangaSeq) {
        emit(state.copyWith(errorManga: () => _asException(e)));
      }
    } finally {
      // A throw must never strand the loading flag (issue #122) — and the
      // remaining phases still run below. Gated by the token (#268).
      if (seq == _mangaSeq) {
        emit(state.copyWith(isLoadingManga: false));
      }
    }

    // The newer init loads the chapters and the similar manga (#268).
    if (seq != _mangaSeq) return;

    await Future.wait([
      initChapter(refresh: !useCache),
      initSimilarManga(refresh: !useCache),
    ]);
  }

  Future<void> initChapter({
    ChapterConfig? config,
    bool refresh = false,
  }) async {
    final seq = ++_chapterSeq;

    emit(
      state.copyWith(
        chapterParameter: state.chapterParameter.copyWith(
          offset: 0,
          page: 1,
          limit: 20,
          orders: state.copyWith(config: config).chapterOrders,
        ),
        chapters: [],
        isLoadingChapters: true,
        // A new epoch reclaims the paging flag from any superseded
        // nextChapter — the flag is per-epoch (see BrowseMangaScreenCubit).
        isPagingNextPageChapter: false,
        showsStoredChapters: false,
        errorChapters: () => null,
        config: config,
      ),
    );

    try {
      if (refresh) await _clearChapterCache();
      if (seq != _chapterSeq) return;

      await _fetchChapter(useCache: !refresh, seq: seq);
    } catch (e) {
      if (seq != _chapterSeq) return;
      emit(state.copyWith(errorChapters: () => _asException(e)));
    } finally {
      // Gated by the token: an older init finishing must not clear the
      // loading state of a newer one that is still in flight (#216).
      if (seq == _chapterSeq) {
        emit(state.copyWith(isLoadingChapters: false));
      }
    }
  }

  Future<void> initSimilarManga({refresh = false}) async {
    final seq = ++_similarSeq;

    emit(
      state.copyWith(
        similarManga: [],
        isLoadingSimilarManga: true,
        isPagingNextPageSimilarManga: false,
        errorSimilarManga: () => null,
      ),
    );

    try {
      await _loadGenreIds(seq: seq, refresh: refresh);
      if (seq != _similarSeq) return;

      // A source that declares its filters gets the first genre only. One of
      // many genres matches almost every title, so the result is like the home
      // list. All genres together often leave only the title itself (#325).
      final filters = state.source?.filters;
      final genres = [...?state.manga?.tags?.map((e) => e.id).nonNulls];

      emit(
        state.copyWith(
          similarMangaParameter: state.similarMangaParameter?.copyWith(
            offset: 0,
            page: 1,
            limit: 20,
            includedTags: filters == null ? genres : [...genres.take(1)],
            excludedTags: [],
          ),
        ),
      );

      if (refresh) await _clearSimilarMangaCache();
      if (seq != _similarSeq) return;

      await _fetchSimilarManga(useCache: !refresh, seq: seq);
    } catch (e) {
      if (seq != _similarSeq) return;
      emit(state.copyWith(errorSimilarManga: () => _asException(e)));
    } finally {
      // Gated by the token, same as initChapter (#216).
      if (seq == _similarSeq) {
        emit(state.copyWith(isLoadingSimilarManga: false));
      }
    }
  }

  Future<void> _fetchManga({required int seq, bool useCache = true}) async {
    final id = state.manga?.id ?? state.mangaId;
    final source = state.source;
    if (id == null || id.isEmpty || source == null) return;

    final result = await _getMangaUseCase.execute(
      mangaId: id,
      source: source,
      useCache: useCache,
    );

    // Drop a superseded answer before emitting (see _fetchChapter, #268).
    if (seq != _mangaSeq) return;

    if (result is Success<Manga>) {
      emit(state.copyWith(manga: result.data));
    }

    if (result is Error<Manga>) {
      emit(state.copyWith(errorManga: () => result.error));
    }

    emit(state.copyWith(isLoadingManga: false));
  }

  /// Gives the genres of a manga their ids, by name, from the genre list of
  /// the source (#325). A title page gives only names, and the source filters
  /// by id. Does nothing when no id is missing or the source cannot filter by
  /// genre. [refresh] loads the list without cache. A list that cannot be
  /// loaded leaves the ids empty. [seq] is the token of the Similar call: a
  /// replaced call does not ask a second time.
  Future<void> _loadGenreIds({required int seq, required bool refresh}) async {
    final source = state.source;
    final filters = source?.filters;
    if (source == null || (filters != null && filters.genres == null)) return;
    if (!_isMissingGenreId) return;

    final loaded = await _fillGenreIds(source: source, useCache: !refresh);
    // Nobody waits for a closed screen or a replaced call.
    if (isClosed || seq != _similarSeq) return;
    // A stored list can miss genres: ask the source once more.
    if (loaded && !refresh && _isMissingGenreId) {
      await _fillGenreIds(source: source, useCache: false);
    }
  }

  bool get _isMissingGenreId {
    return state.manga?.tags?.any((e) => e.id == null) ?? false;
  }

  /// Loads the genre list of [source] one time and gives the genres without an
  /// id the id of the same name. Returns false when the list did not load.
  Future<bool> _fillGenreIds({
    required SourceExternal source,
    required bool useCache,
  }) async {
    final result = await _getTagsUseCase.execute(
      source: source,
      useCache: useCache,
    );
    if (result is! Success<List<Tag>>) return false;

    // Stored titles can hold names with a comma at the end ("Action,").
    String? key(String? name) {
      return name?.trim().replaceFirst(RegExp(r',$'), '').toLowerCase();
    }

    final ids = {
      for (final tag in result.data)
        if (tag.id != null) key(tag.name): tag.id,
    };

    // The manga of now: the detail request can end during the wait.
    final manga = state.manga;
    emit(
      state.copyWith(
        manga: manga?.copyWith(
          tags: manga.tags
              ?.map((e) => e.id != null ? e : e.copyWith(id: ids[key(e.name)]))
              .toList(),
        ),
      ),
    );
    return true;
  }

  Future<void> _clearSimilarMangaCache() async {
    final source = state.source;
    final parameter = state.similarMangaParameter;

    if (source == null || parameter == null) return;

    await _searchMangaUseCase.clear(
      parameter: SourceSearchMangaParameter(
        source: source.name,
        parameter: parameter,
      ),
    );
  }

  Future<void> _fetchSimilarManga({required int seq, bool useCache = true}) async {
    final source = state.source;
    final parameter = state.similarMangaParameter;

    if (source == null || parameter == null) return;

    final result = await _searchMangaUseCase.execute(
      parameter: SourceSearchMangaParameter(
        source: source.name,
        parameter: parameter,
      ),
      useCache: useCache,
    );

    // Drop superseded pages before emitting (see _fetchChapter, #216).
    if (seq != _similarSeq) return;

    if (result is Success<Pagination<Manga>>) {
      final offset = result.data.offset ?? 0;
      final page = result.data.page ?? 0;
      final limit = result.data.limit ?? 0;
      final total = result.data.total ?? 0;
      final mangas = result.data.data ?? [];
      final hasNextPage = result.data.hasNextPage;

      final newMangas = state.similarManga.newFrom(mangas);
      final allMangas = [...state.similarManga, ...newMangas];

      emit(
        state.copyWith(
          similarManga: [...allMangas]
            ..removeWhere((e) => e.id == state.mangaId),
          hasNextPageSimilarManga: hasNextPage ?? allMangas.length < total,
          similarMangaParameter: parameter.copyWith(
            page: page + 1,
            offset: offset + limit,
            limit: limit,
          ),
          errorSimilarManga: () => null,
        ),
      );

      final mangasInLibrary = newMangas.where(
        (e) => state.libraryMangaIds.contains(e.id),
      );
      for (final manga in mangasInLibrary) {
        final mangaId = manga.id;
        if (mangaId == null) continue;
        _prefetchChapterUseCase.prefetchChapters(
          mangaId: mangaId,
          source: source,
        );
      }
    }

    if (result is Error<Pagination<Manga>>) {
      emit(state.copyWith(errorSimilarManga: () => result.error));
    }
  }

  Future<void> _clearChapterCache() async {
    final id = state.manga?.id ?? state.mangaId;
    final source = state.source;
    if (id == null || id.isEmpty || source == null) return;

    await _searchChapterUseCase.clear(
      parameter: SourceSearchChapterParameter(
        source: source.name,
        parameter: state.chapterParameter,
        mangaId: id,
      ),
    );
  }

  Future<void> _fetchChapter({required int seq, bool useCache = true}) async {
    final id = state.manga?.id ?? state.mangaId;
    final source = state.source;
    if (id == null || id.isEmpty || source == null) return;

    final parameter = SourceSearchChapterParameter(
      source: source.name,
      parameter: state.chapterParameter,
      mangaId: id,
    );
    final result = await _searchChapterUseCase.execute(
      parameter: parameter,
      useCache: useCache,
    );

    // Drop superseded pages before emitting: a newer init owns the lane
    // (#216) — a stale append would corrupt the reset list, the pagination
    // parameters and the total.
    if (seq != _chapterSeq) return;

    if (result is Success<Pagination<Chapter>>) {
      final offset = result.data.offset ?? 0;
      final page = result.data.page ?? 0;
      final limit = result.data.limit ?? 0;
      final total = result.data.total ?? 0;
      final chapters = result.data.data ?? [];
      final hasNextPage = result.data.hasNextPage;

      emit(
        state.copyWith(
          chapters: [...state.chapters, ...chapters].distinct(),
          hasNextPageChapter: hasNextPage,
          chapterParameter: state.chapterParameter.copyWith(
            page: page + 1,
            offset: offset + limit,
            limit: limit,
          ),
          totalChapter: total,
          errorChapters: () => null,
          sourceUrlChapter: () => result.data.sourceUrl,
        ),
      );
    }

    if (result is Error<Pagination<Chapter>>) {
      final error = result.error;
      var chapters = <Chapter>[];
      if (isConnectionError(error)) {
        try {
          final stored = await _searchChapterUseCase.stored(
            parameter: parameter,
          );
          chapters = stored.data ?? [];
        } catch (_) {
          // The page then shows [error], the reason why this was needed.
        }
        if (seq != _chapterSeq) return;
      }

      if (chapters.isEmpty) {
        emit(state.copyWith(errorChapters: () => error));
        return;
      }

      // The loaded pages are stored too, so this replaces them: to add the
      // stored chapters would give doubles (issue #385).
      emit(
        state.copyWith(
          chapters: chapters,
          hasNextPageChapter: false,
          totalChapter: chapters.length,
          showsStoredChapters: true,
          errorChapters: () => error,
        ),
      );
    }
  }

  Future<void> nextChapter() async {
    if (state.isLoadingChapters) return;
    if (!state.hasNextPageChapter || state.isPagingNextPageChapter) return;
    // The page belongs to the current epoch: a newer initChapter bumps the
    // token and this response is dropped automatically (#216).
    final seq = _chapterSeq;
    emit(
      state.copyWith(
        isPagingNextPageChapter: true,
        errorChapters: () => null,
      ),
    );
    // A throw must never strand the paging flag (review on #160) — the
    // #122 stall class in the chapter lane.
    try {
      await _fetchChapter(seq: seq);
    } catch (e) {
      if (seq != _chapterSeq) return;
      emit(state.copyWith(errorChapters: () => _asException(e)));
    } finally {
      if (seq == _chapterSeq) {
        emit(state.copyWith(isPagingNextPageChapter: false));
      }
    }
  }

  Future<void> nextSimilarManga() async {
    if (state.isLoadingSimilarManga) return;
    if (!state.hasNextPageSimilarManga || state.isPagingNextPageSimilarManga) {
      return;
    }
    final seq = _similarSeq;
    emit(
      state.copyWith(
        isPagingNextPageSimilarManga: true,
        errorSimilarManga: () => null,
      ),
    );
    try {
      await _fetchSimilarManga(seq: seq);
    } catch (e) {
      if (seq != _similarSeq) return;
      emit(state.copyWith(errorSimilarManga: () => _asException(e)));
    } finally {
      if (seq == _similarSeq) {
        emit(state.copyWith(isPagingNextPageSimilarManga: false));
      }
    }
  }

  /// Toggles [manga] in/out of the library. No-ops while the same manga's
  /// toggle is already in flight (issue #127) — see
  /// BrowseMangaScreenCubit.addToLibrary for the race this prevents.
  /// A failed change is reported in [MangaDetailScreenState.libraryFailure].
  Future<void> addToLibrary({required Manga manga}) async {
    final mangaId = manga.id;
    if (mangaId == null) return;
    if (state.pendingLibraryMangaIds.contains(mangaId)) return;

    emit(
      state.copyWith(
        pendingLibraryMangaIds: {...state.pendingLibraryMangaIds, mangaId},
        libraryFailure: () => null,
      ),
    );
    LibraryFailure? failure;
    try {
      final isRemoving = state.libraryMangaIds.contains(mangaId);
      final result = isRemoving
          ? await _removeFromLibraryUseCase.execute(manga: manga)
          : await _addToLibraryUseCase.execute(manga: manga);
      if (result is Error<bool>) {
        failure = LibraryFailure(isRemoving: isRemoving, error: result.error);
      }
    } finally {
      emit(
        state.copyWith(
          pendingLibraryMangaIds:
              {...state.pendingLibraryMangaIds}..remove(mangaId),
          libraryFailure: () => failure,
        ),
      );
    }
  }

  /// Enqueues every chapter of the manga for prefetching. Re-entry while a
  /// run is already awaiting the chapter list is ignored, and chapters
  /// already sitting in the job queue are skipped — re-tapping the button
  /// must not duplicate the workload (issue #127). A chapter list that cannot
  /// be fetched queues nothing and is not reported (issue #265).
  Future<void> prefetch() async {
    if (state.isPrefetchingAll) return;
    final mangaId = state.manga?.id;
    final source = state.manga?.source?.let(Sources.fromName);
    if (mangaId == null || source == null) return;
    emit(state.copyWith(isPrefetchingAll: true));
    try {
      final List<Chapter> chapters;
      try {
        chapters = await _getAllChapterUseCase.execute(
          source: source,
          mangaId: mangaId,
          parameter: state.chapterParameter.copyWith(
            offset: 0,
            page: 1,
            limit: 20,
          ),
        );
      } catch (_) {
        // prefetch() reports nothing back, so the failure ends here. A
        // returned page error is already logged by GetAllChapterUseCase.
        return;
      }
      for (final chapterId in chapters.map((e) => e.id).nonNulls) {
        if (state.prefetchedChapterIds.contains(chapterId)) continue;
        _prefetchChapterUseCase.prefetchChapter(
          mangaId: mangaId,
          source: source,
          chapterId: chapterId,
        );
      }
    } finally {
      emit(state.copyWith(isPrefetchingAll: false));
    }
  }

  /// Enqueues chapters of the manga as download jobs, scoped by [option]:
  /// unread chapters only, or every chapter.
  ///
  /// "All" means every chapter the fetch below returns, and that fetch is
  /// bounded: `state.chapterParameter` is re-pinned to `limit: 20` per page
  /// and GetAllChapterUseCase stops after its `maxPages = 10`, so at most 200
  /// chapters are ever considered. That bound is inherited verbatim from
  /// [prefetch] and is deliberate (issue #118) — do not raise it here without
  /// the product call it was deferred for: one tap would otherwise be able to
  /// queue 500+ chapter downloads.
  ///
  /// The fetch also runs under `state.chapterParameter`, which carries the
  /// global `translatedLanguage` (GlobalOptionsManager falls back to `english`
  /// when no parameter is stored). A series whose chapters are all in another
  /// language therefore resolves to nothing under "All" — the 200 cap is not
  /// the only reason a run can come back empty. The on-screen unread/downloaded
  /// toggles (ChapterConfig) are display-only and do NOT narrow these targets;
  /// scoping is resolveDownloadChapterIds' job, over read history and the queue.
  ///
  /// Returns how many chapters were enqueued, so the caller can tell real
  /// queueing from "nothing left to download" — the screen shows the
  /// empty-target snackbar on 0 (#119). Throws when the chapter list cannot be
  /// fetched (issue #265), so the screen can say why.
  ///
  /// Reuses prefetch()'s #127 guard (one run at a time) and stages the
  /// enqueued ids into [MangaDetailScreenState.downloadingChapterIds] and
  /// [MangaDetailScreenState.prefetchedChapterIds] *synchronously*: the job
  /// streams only refresh those sets through an async hop, so without the
  /// synchronous emit a double tap re-enqueues everything before the streams
  /// emit. Prefetched chapters are not skipped — a download must be able to
  /// save a chapter that is only in the cache pipeline (#321).
  ///
  /// Unlike the bulk cubits' download, no prefetchManga job is enqueued: this
  /// screen already holds the manga, loaded and DB-synced by init(), and that
  /// job re-fetches (useCache: false) the very record on display. Do not
  /// "restore" the prefetchManga call here without a reason (#119).
  Future<int> download({required DownloadOption option}) async {
    if (state.isPrefetchingAll) return 0;
    final mangaId = state.manga?.id ?? state.mangaId;
    final source = state.source;
    if (mangaId == null || mangaId.isEmpty || source == null) return 0;
    emit(state.copyWith(isPrefetchingAll: true));
    try {
      final chapters = await _getAllChapterUseCase.execute(
        source: source,
        mangaId: mangaId,
        parameter: state.chapterParameter.copyWith(offset: 0, page: 1, limit: 20),
      );
      final targets = resolveDownloadChapterIds(
        chapters: chapters,
        readChapterIds: state.histories.keys.toSet(),
        queuedChapterIds: state.downloadingChapterIds,
        downloadedChapterIds: state.downloadedChapterIds,
        unreadOnly: option == DownloadOption.unread,
      );
      if (targets.isEmpty) return 0;
      final queued = {...state.downloadingChapterIds};
      for (final chapterId in targets) {
        if (queued.contains(chapterId)) continue;
        _downloadUseCase.downloadChapter(
          mangaId: mangaId,
          source: source,
          chapterId: chapterId,
        );
        queued.add(chapterId);
      }
      emit(
        state.copyWith(
          downloadingChapterIds: queued,
          prefetchedChapterIds: {...state.prefetchedChapterIds, ...targets},
        ),
      );
      return targets.length;
    } finally {
      emit(state.copyWith(isPrefetchingAll: false));
    }
  }

  /// Enqueues the chapters of [manga] — the similar-manga long-press menu's
  /// Download (#119). Separate from [download] because that one is scoped to
  /// the manga on screen: routing the menu case through it downloaded whatever
  /// was in state while the snackbar named the long-pressed title.
  ///
  /// Always All semantics. Read history is filtered by manga id
  /// ([_updateHistories]), so state.histories says nothing about [manga], and
  /// the long-press menu offers no Unread entry — nothing is lost by pinning
  /// the scope.
  ///
  /// "All" is bounded exactly as [download]'s is — `limit: 20` per page ×
  /// GetAllChapterUseCase.maxPages = 10 over the same `state.chapterParameter`,
  /// so the same non-English-series caveat (the global `translatedLanguage`)
  /// applies here too. Unlike [download] there is also no in-loop dedup: an id
  /// that repeats across the fetched pages is enqueued twice, and only
  /// JobDao.add's row lookup collapses the duplicate into one job — a known
  /// boundary of this path, deliberately left as-is rather than fixed here.
  ///
  /// Deliberately does NOT stage the enqueued ids into
  /// [MangaDetailScreenState.prefetchedChapterIds]: that set renders the
  /// on-screen chapter rows' spinners, and another series' ids would light up
  /// rows that belong elsewhere. Passes no downloaded ids to the resolver:
  /// the download job skips complete chapters itself (#321).
  ///
  /// Shares download()'s isPrefetchingAll lane, so only one bulk run holds the
  /// chapter list at a time and a repeat long-press re-enqueues nothing.
  /// Returns the enqueued count, same contract as [download]; the screen's
  /// handler checks isPrefetchingAll before it calls, so the only 0 that
  /// reaches its snackbar is the genuine "nothing left to queue". Throws when
  /// the chapter list cannot be fetched, as [download] does (issue #265).
  Future<int> downloadManga({required Manga manga}) async {
    if (state.isPrefetchingAll) return 0;
    final mangaId = manga.id;
    // The similar list is fetched with state.source, so that is the resolver
    // for every entry in it — [manga]'s own source string is not read.
    final source = state.source;
    if (mangaId == null || mangaId.isEmpty || source == null) return 0;
    emit(state.copyWith(isPrefetchingAll: true));
    try {
      final chapters = await _getAllChapterUseCase.execute(
        source: source,
        mangaId: mangaId,
        parameter: state.chapterParameter.copyWith(offset: 0, page: 1, limit: 20),
      );
      final targets = resolveDownloadChapterIds(
        chapters: chapters,
        readChapterIds: const {},
        queuedChapterIds: state.downloadingChapterIds,
        downloadedChapterIds: const {},
        unreadOnly: false,
      );
      for (final chapterId in targets) {
        _downloadUseCase.downloadChapter(
          mangaId: mangaId,
          source: source,
          chapterId: chapterId,
        );
      }
      return targets.length;
    } finally {
      emit(state.copyWith(isPrefetchingAll: false));
    }
  }

  /// Queues the details and the chapter list of [manga], a title of the similar
  /// list, as Prefetch does on the browse screen (#328).
  ///
  /// Skips a title that already has a job in the queue. Its id goes into
  /// [MangaDetailScreenState.prefetchedMangaIds] at once, so that its card shows
  /// the spinner and a second call queues nothing. Use [prefetch] for the pages
  /// of the open title.
  void prefetchManga({required Manga manga}) {
    final id = manga.id;
    // The resolver for each similar title, see [downloadManga].
    final source = state.source;
    if (id == null || id.isEmpty || source == null) return;
    if (state.prefetchedMangaIds.contains(id)) return;
    _prefetchMangaUseCase.prefetchManga(mangaId: id, source: source);
    _prefetchChapterUseCase.prefetchChapters(mangaId: id, source: source);
    emit(state.copyWith(prefetchedMangaIds: {...state.prefetchedMangaIds, id}));
  }

  /// Enqueues a single chapter as a download job — the chapter row's
  /// long-press action (#119, #321). Same path as the bulk [download] without
  /// the scoping step: one id, no resolver. A chapter that is only being
  /// prefetched is not skipped, so a download can still save it.
  ///
  /// Stages the id into [MangaDetailScreenState.downloadingChapterIds] and
  /// [MangaDetailScreenState.prefetchedChapterIds] synchronously for the
  /// reason download() does — the job streams only refresh those sets through
  /// an async hop, so a repeat long-press would otherwise enqueue a duplicate
  /// job. The chapter row renders its spinner from those sets, so the user
  /// sees the tap land and the already-queued long-press above is a no-op.
  void downloadChapter({required String chapterId}) {
    final mangaId = state.manga?.id ?? state.mangaId;
    final source = state.source;
    if (mangaId == null || mangaId.isEmpty || source == null) return;
    if (state.downloadingChapterIds.contains(chapterId)) return;
    _downloadUseCase.downloadChapter(
      mangaId: mangaId,
      source: source,
      chapterId: chapterId,
    );
    emit(
      state.copyWith(
        downloadingChapterIds: {...state.downloadingChapterIds, chapterId},
        prefetchedChapterIds: {...state.prefetchedChapterIds, chapterId},
      ),
    );
  }

  Future<void> recrawl({
    required BuildContext context,
    required String url,
  }) async {
    // Await the re-crawl before refreshing: it evicts the cached script
    // results only after the webview closes, so starting the fetches early
    // serves the stale result (#130).
    await _recrawlUseCase.execute(context: context, url: url);
    if (isClosed) return;
    await init(useCache: false);
  }
}

/// Fits any thrown object into the state's `Exception?` error field.
Exception _asException(Object error) {
  return error is Exception ? error : Exception(error.toString());
}
