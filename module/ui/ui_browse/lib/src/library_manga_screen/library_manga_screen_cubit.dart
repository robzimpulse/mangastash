import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/foundation.dart';
import 'package:safe_bloc/safe_bloc.dart';

import '../util/library_failure.dart';
import 'library_manga_screen_state.dart';

class LibraryMangaScreenCubit extends Cubit<LibraryMangaScreenState>
    with AutoSubscriptionMixin {
  final PrefetchMangaUseCase _prefetchMangaUseCase;
  final PrefetchChapterUseCase _prefetchChapterUseCase;
  final RemoveFromLibraryUseCase _removeFromLibraryUseCase;
  final GetMangaFromUrlUseCase _getMangaFromUrlUseCase;
  final AddToLibraryUseCase _addToLibraryUseCase;

  LibraryMangaScreenCubit({
    LibraryMangaScreenState initialState = const LibraryMangaScreenState(),
    required ListenMangaFromLibraryUseCase listenMangaFromLibraryUseCase,
    required this._prefetchMangaUseCase,
    required this._removeFromLibraryUseCase,
    required ListenPrefetchUseCase listenPrefetchMangaUseCase,
    required this._prefetchChapterUseCase,
    required this._getMangaFromUrlUseCase,
    required this._addToLibraryUseCase,
    required ListenSourcesUseCase listenSourcesUseCase,
  })  : super(
          initialState.copyWith(
            sources: listenSourcesUseCase.sourceStateStream.valueOrNull ?? const [],
          ),
        ) {
    addSubscription(
      listenMangaFromLibraryUseCase.libraryStateStream
          .distinct()
          .listen(_updateLibraryState),
    );
    addSubscription(
      listenPrefetchMangaUseCase.mangaIdsStream
          .distinct()
          .listen(_updatePrefetchState),
    );
    addSubscription(
      listenSourcesUseCase.sourceStateStream.distinct().listen(
        (sources) => emit(state.copyWith(sources: sources)),
      ),
    );
  }

  void _updateLibraryState(List<Manga> libraryState) async {
    emit(state.copyWith(mangas: libraryState));
  }

  void _updatePrefetchState(Set<String> prefetchedMangaIds) {
    emit(state.copyWith(prefetchedMangaIds: prefetchedMangaIds));
  }

  /// Enqueues [mangas] (manga details + chapter list) for prefetching.
  /// Mangas already sitting in the job queue are skipped — re-tapping the
  /// prefetch-all button must not duplicate the workload (issue #127).
  /// The enqueued ids are emitted into state synchronously (review on
  /// #175): the mangaIdsStream hop is async, so without this a second tap
  /// before its emission reads a stale set and re-enqueues everything.
  void prefetch({required List<Manga> mangas}) {
    final queuedIds = {...state.prefetchedMangaIds};
    var didEnqueue = false;
    for (final manga in mangas) {
      final id = manga.id;
      final source = manga.source?.let(Sources.fromName);
      if (id == null || source == null) continue;
      if (queuedIds.contains(id)) continue;
      _prefetchMangaUseCase.prefetchManga(mangaId: id, source: source);
      _prefetchChapterUseCase.prefetchChapters(mangaId: id, source: source);
      queuedIds.add(id);
      didEnqueue = true;
    }
    if (didEnqueue) {
      emit(state.copyWith(prefetchedMangaIds: queuedIds));
    }
  }

  /// Removes [manga] from the library. A failure is emitted as
  /// [LibraryMangaScreenState.libraryFailure].
  Future<void> remove({required Manga manga}) async {
    emit(state.copyWith(libraryFailure: () => null));
    final result = await _removeFromLibraryUseCase.execute(manga: manga);
    if (result is Error<bool>) {
      _reportLibraryFailure(isRemoving: true, error: result.error);
    }
  }

  void _reportLibraryFailure({
    required bool isRemoving,
    required Exception error,
  }) {
    emit(
      state.copyWith(
        libraryFailure: () =>
            LibraryFailure(isRemoving: isRemoving, error: error),
      ),
    );
  }

  /// Enqueues [manga] and its full chapter list for prefetching — the same
  /// two jobs prefetch() enqueues (#119). Resolves the source by name because
  /// [Manga.source] holds the source *name*, not the SourceExternal the use
  /// cases take; an unknown name has no source to enqueue against, so the
  /// action no-ops.
  ///
  /// Skips a manga already sitting in the job queue, and stages the enqueued
  /// id into state synchronously — the same two guards prefetch() above uses
  /// (issue #127 / review on #175): mangaIdsStream refreshes
  /// prefetchedMangaIds through an async hop, so without the emit a second tap
  /// before it fires reads a stale set. JobDao.add also skips a duplicate, but
  /// only while the first job is still queued; after that a second enqueue
  /// runs the whole work again.
  void download({required Manga manga}) {
    final id = manga.id;
    final source = manga.source?.let(Sources.fromName);
    if (id == null || source == null) return;
    if (state.prefetchedMangaIds.contains(id)) return;
    _prefetchMangaUseCase.prefetchManga(mangaId: id, source: source);
    _prefetchChapterUseCase.prefetchChapters(mangaId: id, source: source);
    emit(state.copyWith(prefetchedMangaIds: {...state.prefetchedMangaIds, id}));
  }

  /// Adds a manga from a pasted [url]. Failures (unparseable URL, unknown
  /// source host, or a failed fetch) emit [LibraryMangaScreenState.addMangaError]
  /// — surfaced as a snackbar by the screen — instead of being silently
  /// swallowed. A successful (or duplicate) add clears any previous error so
  /// a later equal-value failure still emits (bloc suppresses ==-equal
  /// states and Exception compares by identity). A failed library write after
  /// a good fetch emits [LibraryMangaScreenState.libraryFailure].
  Future<void> add({required String url}) async {
    final uri = Uri.tryParse(url);
    final source = uri?.source;
    if (uri == null || source == null) {
      emit(
        state.copyWith(
          addMangaError: () => Exception('Unsupported manga url: $url'),
        ),
      );
      return;
    }

    final result = await _getMangaFromUrlUseCase.execute(
      source: source,
      url: url,
    );

    if (result is Success<Manga>) {
      final alreadySaved = state.mangas
          .map((e) => e.id)
          .contains(result.data.id);
      _clearAddMangaError();
      if (alreadySaved) return;
      emit(state.copyWith(libraryFailure: () => null));
      final written = await _addToLibraryUseCase.execute(manga: result.data);
      if (written is Error<bool>) {
        _reportLibraryFailure(isRemoving: false, error: written.error);
      }
      return;
    }

    if (result is Error<Manga>) {
      emit(state.copyWith(addMangaError: () => result.error));
    }
  }

  /// Resets [LibraryMangaScreenState.addMangaError] when it is set — a stale
  /// error would otherwise keep the snackbar listener armed against the next
  /// identical failure.
  void _clearAddMangaError() {
    if (state.addMangaError == null) return;
    emit(state.copyWith(addMangaError: () => null));
  }

  void update({bool? isSearchActive, String? mangaTitle}) {
    // Closing search resets the title filter (issue #124): a stale title
    // would otherwise re-filter the grid invisibly the next time search is
    // opened with an empty field.
    final isClosing = isSearchActive == false;
    final ValueGetter<String?>? title;
    if (isClosing) {
      title = () => null;
    } else if (mangaTitle != null && mangaTitle.isNotEmpty) {
      title = () => mangaTitle;
    } else if (mangaTitle != null) {
      // Backspacing the field to empty fires onChanged('') — clear the
      // filter rather than storing '' (contains('') keeps titled rows but
      // hides null-titled ones; review on #159).
      title = () => null;
    } else {
      title = null;
    }
    emit(
      state.copyWith(isSearchActive: isSearchActive, mangaTitle: title),
    );
  }
}
