import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';

import '../../exception/source_disabled_exception.dart';
import '../source/listen_sources_use_case.dart';

/// Adds a manga row to the library. Adding is refused (no DB write) while the
/// manga's source is disabled: the managers filter disabled-source rows out of
/// the library streams, so the row would be invisible yet block a later add
/// once the source is re-enabled (and would appear "not in library" while
/// disabled, mirroring a remove on an enabled source).
class AddToLibraryUseCase {
  final LibraryDao _libraryDao;
  final ListenSourcesUseCase _listenSourcesUseCase;
  final LogBox _logBox;

  AddToLibraryUseCase({
    required this._libraryDao,
    required this._listenSourcesUseCase,
    required this._logBox,
  });

  Future<Result<bool>> execute({required Manga manga}) async {
    final mangaId = manga.id;

    if (mangaId == null) {
      return Error(Exception('Manga id is null'));
    }

    final source = manga.source;
    if (source == null) {
      return Error(Exception('Manga source is null'));
    }
    final enabled = {
      ..._listenSourcesUseCase.sourceStateStream.valueOrNull?.map((e) => e.name) ??
          const <String>[],
    };
    if (!enabled.contains(source)) {
      return Error(SourceDisabledException(sourceName: source));
    }

    try {
      await _libraryDao.add(mangaId);
      return Success(true);
    } catch (e, st) {
      // The screens show the Error to the user. An entry with `error` also
      // goes to the crash reporter (LogBoxBridge).
      _logBox.log(
        'Failed to add manga to library',
        extra: {'source': source, 'mangaId': mangaId},
        name: runtimeType.toString(),
        error: e,
        stackTrace: st,
      );
      return Error(e);
    }
  }
}
