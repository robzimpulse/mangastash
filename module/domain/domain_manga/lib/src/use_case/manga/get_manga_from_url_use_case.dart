// GetMangaFromUrlUseCase: series details for a pasted series URL. For a
// scripted source they are served from MangaDao when complete, else fetched via
// `SourceExternal.manga(url:)` (issue #115) and validated by
// requireDetailFields (a failure evicts the runner's cached result). A
// MangaDex link has no page to scrape: its manga id goes to GetMangaUseCase
// (issue #267).
//
// Usage: `await useCase.execute(source: s, url: link)`.
//
// `source` only carries the name: `execute` re-resolves it through the
// SourceRegistry, so a screen that captured the adapter before the user saved
// an edited script (Fix source) still runs the saved code.
//
// Connection errors (issue #358): the same rule as in GetMangaUseCase, a
// stored copy without all details is returned when the connection fails.
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';

import '../../extension/connection_error.dart';
import '../../extension/data_scrapped_extension.dart';
import '../../extension/map_network_error.dart';
import '../../extension/scrapped_validation_extension.dart';
import '../../extension/source_moved_extension.dart';
import '../../manager/source_registry.dart';
import '../../mixin/sync_mangas_mixin.dart';
import 'get_manga_use_case.dart';

class GetMangaFromUrlUseCase with SyncMangasMixin {
  static final RegExp _uuid = RegExp(
    r'^[0-9a-f-]{36}$',
    caseSensitive: false,
  );

  final RunSourceScriptUseCase _runner;
  final MangaDao _mangaDao;
  final LogBox _logBox;
  final SourceRegistry _registry;
  final GetMangaUseCase _getMangaUseCase;

  GetMangaFromUrlUseCase({
    required this._runner,
    required this._registry,
    required this._mangaDao,
    required this._logBox,
    required this._getMangaUseCase,
  });

  Future<Manga> _scrapping({
    required SourceExternal source,
    required String url,
    bool useCache = true,
  }) async {
    final scrapped = await source.manga(url: url, useCache: useCache);

    // A detail page always names its series — a missing title means the
    // detail selectors drifted. Fail before the sync writes a null-title
    // manga into the DB (issue #114).
    final valid = await validateOrEvict(
      _runner,
      url: url,
      validate: () {
        return scrapped.requireDetailFields(source: source.name, url: url);
      },
    );

    final manga = await valid.convert(logbox: _logBox);

    return manga.copyWith(source: source.name, webUrl: url);
  }

  /// The manga id of a MangaDex link: the UUID after `title` in the path. The
  /// name and the query that can follow it are ignored.
  String _mangadexId(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    final id = segments.skipWhile((e) => e != 'title').elementAtOrNull(1);

    if (id == null || !_uuid.hasMatch(id)) {
      throw Exception('$url is not a MangaDex manga link');
    }

    return id;
  }

  Future<Result<Manga>> execute({
    required SourceExternal source,
    required String url,
    bool useCache = true,
  }) async {
    Manga? manga;
    try {
      final resolved = _registry.fromName(source.name) ?? source;

      if (resolved.builtIn) {
        return await _getMangaUseCase.execute(
          source: resolved,
          mangaId: _mangadexId(url),
          useCache: useCache,
        );
      }

      final raw = await _mangaDao.search(webUrls: [url]);
      manga = Manga.fromDatabase(raw.firstOrNull);

      // Moved-source freeze (issue #206), the same gate GetMangaUseCase
      // applies first: a stored manga whose webUrl the resolved source no
      // longer serves is returned as-is — useCache and propertiesFilled
      // are ignored and no scrape runs, so a new-domain result can never
      // attach to it (issue #220: this use case was missed when the gate
      // was added).
      if (manga != null && resolved.movedHostOf(manga.webUrl) != null) {
        return Success(manga);
      }

      if (manga != null && manga.propertiesFilled && useCache) {
        return Success(manga);
      }

      final results = await sync(
        dao: _mangaDao,
        values: [
          await _scrapping(
            source: resolved,
            url: (manga?.webUrl).or(url),
            useCache: useCache,
          ),
        ],
        logBox: _logBox,
        tagsComplete: true,
      );

      final result = results.firstOrNull;

      if (result == null) {
        throw DataNotFoundException();
      }

      return Success(result);
    } catch (e) {
      final error = mapNetworkError(e);
      if (manga != null && useCache && isConnectionError(error)) {
        return Success(manga);
      }
      return Error(error);
    }
  }
}
