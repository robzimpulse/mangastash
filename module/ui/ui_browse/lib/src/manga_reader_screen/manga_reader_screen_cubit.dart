// MangaReaderScreenCubit: state of the chapter reader (images,
// neighbours, prefetch) on top of GetChapterUseCase. `recrawl` opens a
// URL in the visible webview; once it closes the cached script results
// for that URL are evicted (issue #115) and the chapter reloads. `close`
// marks the chapter as read only if a page image was shown (issue #324).
//
// Usage: provided by MangaReaderScreen.create; call `init`, `recrawl`, and
// `onPageShown` when a page image is on screen.
import 'package:collection/collection.dart';
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'manga_reader_screen_state.dart';

class MangaReaderScreenCubit extends Cubit<MangaReaderScreenState>
    with AutoSubscriptionMixin {
  final RecrawlUseCase _recrawlUseCase;
  final GetChapterUseCase _getChapterUseCase;
  final UpdateChapterUseCase _updateChapterUseCase;
  final PrefetchChapterUseCase _prefetchChapterUseCase;
  final GetNeighbourChapterUseCase _getNeighbourChapterUseCase;
  final ListenPrefetchChapterConfig _listenPrefetchChapterConfig;
  final LogBox _logBox;

  /// Monotonic request token: every init() bumps it, and answers of an older
  /// init are dropped before emitting (issue #268; same pattern as
  /// BrowseMangaScreenCubit).
  int _seq = 0;

  /// True once the reader showed a page image. Not part of the state: an emit
  /// for each page would rebuild the reader (issue #324).
  bool _hasShownPage = false;

  MangaReaderScreenCubit({
    required this._getChapterUseCase,
    required MangaReaderScreenState initialState,
    required this._updateChapterUseCase,
    required ListenSearchParameterUseCase listenSearchParameterUseCase,
    required this._recrawlUseCase,
    required this._prefetchChapterUseCase,
    required this._getNeighbourChapterUseCase,
    required this._listenPrefetchChapterConfig,
    required this._logBox,
  }) : super(
         initialState.copyWith(
           parameter: listenSearchParameterUseCase
               .searchParameterState
               .valueOrNull
               ?.let((e) => SearchChapterParameter.from(e)),
         ),
       );

  /// Records that the reader shows a page image. Call it for each shown
  /// page; [close] then marks the chapter as read.
  void onPageShown() => _hasShownPage = true;

  @override
  Future<void> close() async {
    try {
      final chapterId = state.chapterId;
      if (chapterId != null && _hasShownPage) {
        await _updateChapterUseCase.updateLastRead(chapterId: chapterId);
      }
    } finally {
      // A failing updateLastRead must not skip the cubit's own teardown
      // (#215): super.close() cancels this cubit's tracked subscriptions
      // and marks it closed — skipping it leaks both.
      await super.close();
    }
  }

  Future<void> init({bool useCache = true}) async {
    final seq = ++_seq;
    emit(state.copyWith(error: () => null));
    await Future.wait([
      _fetchChapter(useCache: useCache, seq: seq),
      _fetchNeighbourChapter(seq: seq),
      _prefetchNeighbourChapter(),
    ]);
  }

  Future<void> _fetchNeighbourChapter({required int seq}) async {
    final chapterId = state.chapterId;
    if (chapterId == null) return;

    emit(state.copyWith(isLoadingNeighbourChapters: true));

    try {
      final nextChapter = await _getNeighbourChapterUseCase.execute(
        chapterId: chapterId,
        count: 1,
        direction: NextChapterDirection.next,
      );
      final prevChapter = await _getNeighbourChapterUseCase.execute(
        chapterId: chapterId,
        count: 1,
        direction: NextChapterDirection.previous,
      );

      if (seq != _seq) return;

      emit(
        state.copyWith(
          previousChapterId: prevChapter.firstOrNull?.id,
          nextChapterId: nextChapter.firstOrNull?.id,
          isLoadingNeighbourChapters: false,
        ),
      );
    } catch (e, st) {
      // Only logged: an error in the state takes the place of the pages (#368).
      _logBox.log(
        'Failed to find the neighbour chapters',
        extra: {'chapterId': chapterId, 'mangaId': state.mangaId},
        name: runtimeType.toString(),
        error: e,
        stackTrace: st,
      );
    } finally {
      if (seq == _seq) {
        emit(state.copyWith(isLoadingNeighbourChapters: false));
      }
    }
  }

  /// Best-effort: a failure is only logged, the chapter stays readable
  /// (issue #268).
  Future<void> _prefetchNeighbourChapter() async {
    final chapterId = state.chapterId;
    if (chapterId == null) return;

    try {
      final config = _listenPrefetchChapterConfig;
      final next = await _getNeighbourChapterUseCase.execute(
        chapterId: chapterId,
        count: config.numOfPrefetchedNextChapter.valueOrNull ?? 0,
        direction: NextChapterDirection.next,
      );
      final prev = await _getNeighbourChapterUseCase.execute(
        chapterId: chapterId,
        count: config.numOfPrefetchedPrevChapter.valueOrNull ?? 0,
        direction: NextChapterDirection.previous,
      );

      for (final chapter in [...next, ...prev]) {
        final chapterId = chapter.id;
        final mangaId = state.mangaId;
        final source = state.source;
        if (chapterId == null || mangaId == null || source == null) continue;
        _prefetchChapterUseCase.prefetchChapter(
          mangaId: mangaId,
          chapterId: chapterId,
          source: source,
        );
      }
    } catch (e, st) {
      _logBox.log(
        'Failed to prefetch the neighbour chapters',
        extra: {'chapterId': chapterId, 'mangaId': state.mangaId},
        name: runtimeType.toString(),
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> _fetchChapter({required int seq, bool useCache = true}) async {
    final chapterId = state.chapterId;
    final mangaId = state.mangaId;
    final source = state.source;

    if (chapterId == null || mangaId == null || source == null) {
      emit(
        state.copyWith(
          error: () => Exception('Empty chapter id or manga id or source'),
        ),
      );
      return;
    }

    emit(state.copyWith(isLoading: true));

    // GetChapterUseCase catches everything today, so this is defensive
    // (#215 triage): a throw must still reset the loading flag or the
    // reader strands on an infinite spinner.
    try {
      final response = await _getChapterUseCase.execute(
        chapterId: chapterId,
        mangaId: mangaId,
        source: source,
        useCache: useCache,
      );

      if (seq != _seq) return;

      if (response is Success<Chapter>) {
        emit(state.copyWith(chapter: response.data));
      }

      if (response is Error<Chapter>) {
        emit(state.copyWith(error: () => response.error));
      }
    } catch (e) {
      if (seq != _seq) return;
      emit(state.copyWith(error: () => e is Exception ? e : Exception(e)));
    } finally {
      if (seq == _seq) {
        emit(state.copyWith(isLoading: false));
      }
    }
  }

  Future<void> recrawl({
    required BuildContext context,
    required String url,
  }) async {
    await _recrawlUseCase.execute(context: context, url: url);
    if (isClosed) return;
    await init(useCache: false);
  }

  void set({double? progress}) {
    emit(state.copyWith(progress: progress));
  }

  Future<void> removeImage({required String url}) async {
    final chapterId = state.chapterId;
    if (chapterId == null) return;
    await _updateChapterUseCase.removeImage(
      chapterId: chapterId,
      imageUrls: [url],
    );
    await init();
  }
}
