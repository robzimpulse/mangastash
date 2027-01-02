// GetTagsUseCase: a source's genre list, served from TagDao when it holds a
// genre list (rows with tag ids), else fetched — MangaDex via MangaService,
// scripted sources via `SourceExternal.tagsUrl()` + `tags(url:)` (issue #115).
// Entries of a script without an id or a name are dropped; a list without a
// usable entry is an error (`requireTagFields`, issue #375).
//
// Usage: `await useCase.execute(source: s, useCache: false)`.
//
// `source` only carries the name: `execute` re-resolves it through the
// SourceRegistry, so a screen that captured the adapter before the user saved
// an edited script (Fix source) still runs the saved code.
import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

import '../../extension/data_scrapped_extension.dart';
import '../../extension/map_network_error.dart';
import '../../extension/scrapped_validation_extension.dart';
import '../../manager/source_registry.dart';
import '../../mixin/sync_tags_mixin.dart';

class GetTagsUseCase with SyncTagsMixin {
  final MangaService _mangaService;
  final TagDao _tagDao;
  final LogBox _logBox;
  final SourceRegistry _registry;
  final RunSourceScriptUseCase _runner;

  const GetTagsUseCase({
    required this._mangaService,
    required this._tagDao,
    required this._logBox,
    required this._registry,
    required this._runner,
  });

  Future<List<Tag>> _mangadex() async {
    final result = await _mangaService.tags();

    final tags = result.data;

    if (tags == null) {
      throw DataNotFoundException();
    }

    return [...tags.map((e) => Tag.from(data: e))];
  }

  Future<List<Tag>> _scrapping({
    required SourceExternal source,
    bool useCache = true,
  }) async {
    // Most sources list their genres on the search page (tagsUrl falls back
    // to searchUrl(page: 1)); sources whose tag list lives elsewhere define
    // tagsUrl (WeebCentral: the checkboxes are only on /search, not the
    // /search/data fragment).
    final url = await source.tagsUrl();
    final result = await source.tags(url: url, useCache: useCache);
    final tags = await validateOrEvict(
      _runner,
      url: url,
      validate: () => result.requireTagFields(
        source: source.name,
        url: url,
        logBox: _logBox,
      ),
    );

    return [...tags.map((e) => e.convert())];
  }

  Future<Result<List<Tag>>> execute({
    required SourceExternal source,
    bool useCache = true,
  }) async {
    try {
      final resolved = _registry.fromName(source.name) ?? source;
      final cache = await _tagDao.search(sources: [resolved.name]);
      // Name-only rows (manga detail syncs, the schema v6 repair) are not
      // genres of the list: they cannot filter. Without any row with a tag id
      // the cache is a miss.
      final tags = [...cache.map(Tag.fromDrift).where((e) => e.id != null)];
      if (tags.isNotEmpty && useCache) return Success(tags);

      final data =
          resolved.builtIn
              ? await _mangadex()
              : await _scrapping(source: resolved, useCache: useCache);

      final result = await sync(
        dao: _tagDao,
        values: [...data.map((e) => e.copyWith(source: resolved.name))],
        logBox: _logBox,
      );

      return Success(result);
    } catch (e) {
      return Error(mapNetworkError(e));
    }
  }
}
