// LibraryManager streams the library table and filters it to manga whose
// source is in the enabled-sources set (streamed by ListenSourcesUseCase), so
// disabled sources stay hidden app-wide. Constructor requires the use case;
// pass the concrete ListenSourcesUseCase (e.g. GlobalOptionsManager) in prod.
// All listeners share one query, held from construction until `dispose()`
// (issue #265).
import 'dart:async';

import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:rxdart/rxdart.dart';

import '../use_case/library/listen_manga_from_library_use_case.dart';
import '../use_case/source/listen_sources_use_case.dart';

class LibraryManager implements ListenMangaFromLibraryUseCase {
  // Unseeded, and fed by a kept subscription: a `shareReplay` stream closes
  // when its last listener leaves and cannot serve a later one.
  final _state = BehaviorSubject<List<Manga>>();
  late final StreamSubscription<List<Manga>> _subscription;

  LibraryManager({
    required LibraryDao libraryDao,
    required ListenSourcesUseCase listenSourcesUseCase,
  }) {
    _subscription =
        Rx.combineLatest2<List<MangaModel>, List<SourceExternal>, List<Manga>>(
          libraryDao.stream,
          listenSourcesUseCase.sourceStateStream,
          (models, sources) {
            // The enabled set is keyed by SourceExternal.name; a rename of a
            // source's name string would silently hide its rows (pre-existing
            // coupling, not refactored here).
            final enabled = {...sources.map((e) => e.name)};
            return [
              for (final model in models)
                if (model.manga?.source case final source? when enabled.contains(source))
                  Manga.fromDatabase(model)!,
            ];
          },
        ).listen(_state.add, onError: _state.addError);
  }

  /// Ends the shared query and closes the streams.
  Future<void> dispose() async {
    await _subscription.cancel();
    await _state.close();
  }

  @override
  Stream<List<Manga>> get libraryStateStream => _state.stream;

  @override
  Stream<Set<String>> get libraryMangaIds {
    return _state.stream.map((data) => {...data.map((e) => e.id).nonNulls});
  }
}
