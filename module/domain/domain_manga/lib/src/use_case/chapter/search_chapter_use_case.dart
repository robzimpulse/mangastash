// SearchChapterUseCase: the chapter list of a manga, cached for 30 minutes
// per SourceSearchChapterParameter and script version
// (`SourceCacheVersion.cacheVersion`, so a saved script edit never serves the
// old script's rows) and synced into ChapterDao. MangaDex pages
// through ChapterRepository.feed; scripted sources (issue #115) resolve the
// list page with `SourceExternal.chaptersUrl` and read every row in one
// `chapters` call, validated by requireChapterFields (a failure evicts the
// runner's cached result).
//
// Usage: `await useCase.execute(parameter: p)` → Result<Pagination<Chapter>>;
// `await useCase.clear(parameter: p)` drops the cached pages of that manga and
// the script results of its chapter-list URL before a refresh.
//
// Moved-source gate (issue #206): when the source no longer serves the
// stored manga's webUrl host (`movedHostOf` != null), execute() never
// scrapes — it returns the stored chapters of `parameter.mangaId` as a
// single page (empty when none are stored, `hasNextPage: false`) before the
// cache read, with no DB sync and no cache write.
//
// No connection (issue #385): execute() returns the error, also when chapters
// are stored, because Download and the library update must see that the request
// failed. The title page then asks for `stored(parameter: p)`.
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

import '../../extension/data_scrapped_extension.dart';
import '../../extension/map_network_error.dart';
import '../../extension/scrapped_validation_extension.dart';
import '../../extension/source_cache_version_extension.dart';
import '../../extension/source_moved_extension.dart';
import '../../manager/source_registry.dart';
import '../../mixin/sort_chapters_mixin.dart';
import '../../mixin/sync_chapters_mixin.dart';

class SearchChapterUseCase with SyncChaptersMixin, SortChaptersMixin {
  final ChapterRepository _chapterRepository;
  final RunSourceScriptUseCase _runner;
  final SourceRegistry _registry;
  final SearchChapterCacheManager _searchChapterCacheManager;
  final ChapterDao _chapterDao;
  final MangaDao _mangaDao;
  final LogBox _logBox;

  const SearchChapterUseCase({
    required this._chapterRepository,
    required this._runner,
    required this._registry,
    required this._searchChapterCacheManager,
    required this._chapterDao,
    required this._mangaDao,
    required this._logBox,
  });

  Future<Pagination<Chapter>> _mangadex({
    required SearchChapterParameter parameter,
    required String mangaId,
  }) async {
    final result = await _chapterRepository.feed(
      mangaId: mangaId,
      parameter: parameter.copyWith(
        includes: [Include.scanlationGroup, ...?parameter.includes],
      ),
    );

    final data = result.data ?? [];
    final offset = result.offset?.toInt() ?? 0;
    final limit = result.limit?.toInt() ?? 0;
    final total = result.total?.toInt() ?? 0;

    return Pagination(
      data: [
        for (final value in data)
          Chapter.from(data: value).copyWith(
            mangaId: mangaId,
            readableAt: await value.attributes?.readableAt?.asDateTime(
              logbox: _logBox,
            ),
            publishAt: await value.attributes?.publishAt?.asDateTime(
              logbox: _logBox,
            ),
          ),
      ],
      offset: offset,
      limit: limit,
      total: total,
      hasNextPage: offset + data.length < total,
    );
  }

  Future<Pagination<Chapter>> _scrapping({
    required SourceExternal source,
    required SearchChapterParameter parameter,
    required String mangaId,
    bool useCache = true,
  }) async {
    final raw = await _mangaDao.search(ids: [mangaId]);
    final result = Manga.fromDatabase(raw.firstOrNull);
    final url = result?.webUrl;

    if (url == null) {
      throw DataNotFoundException();
    }

    // Sources can redirect the chapter list away from the series page
    // (WeebCentral's full-chapter-list endpoint, issue #161) — resolve the
    // fetch URL once and use it for both the open and the parse-error
    // context, or recrawling reopens the series page instead of the
    // endpoint that actually failed to parse (review on #178).
    final fetchUrl = await source.chaptersUrl(webUrl: url);
    final scraps = await source.chapters(url: fetchUrl, useCache: useCache);

    // A series page always carries chapter rows when parsed correctly —
    // zero (or all-invalid) rows is selector drift, not an empty library
    // (issue #114). Fail before the sync/cache writes persist it.
    final valid = await validateOrEvict(
      _runner,
      url: fetchUrl,
      validate:
          () => scraps.requireChapterFields(
            source: source.name,
            url: fetchUrl,
            logBox: _logBox,
          ),
    );

    final chapters = await Future.wait(
      valid.map((e) => e.convert(logbox: _logBox)),
    );

    // Scraped sources serve the entire chapter list in a single document —
    // there is no second page to fetch. Hand back the complete sorted list
    // and report hasNextPage: false so the UI's load-more (and
    // GetAllChapterUseCase's page recursion) stops after one fetch instead
    // of re-parsing the same document per 20-chapter slice.
    final data = sortChapters(chapters: chapters, parameter: parameter);

    return Pagination(
      data: data,
      page: parameter.page,
      limit: parameter.limit,
      total: chapters.length,
      hasNextPage: false,
      sourceUrl: url,
    );
  }

  /// Removes every cached chapter list of the manga of [parameter], so that
  /// the next [execute] asks the source again.
  ///
  /// The order, the language and the page do not matter: an old list in
  /// another order came back when the user changed the order (#364).
  Future<void> clear({required SourceSearchChapterParameter parameter}) async {
    final raw = await _mangaDao.search(ids: [parameter.mangaId]);
    final result = Manga.fromDatabase(raw.firstOrNull);
    final url = result?.webUrl;
    final data = await _searchChapterCacheManager.keys;
    final List<Future<void>> promises = [];
    for (final value in data) {
      final key = SourceSearchChapterParameter.fromJsonString(
        stripCacheVersion(value),
      );
      if (key == null) continue;
      if (key.source != parameter.source) continue;
      if (key.mangaId != parameter.mangaId) continue;
      promises.add(_searchChapterCacheManager.removeFile(value));
    }
    if (url != null) {
      // The fetch (and therefore the cached script result) uses the
      // source-derived URL — for WeebCentral that is the full-chapter-list
      // endpoint, not the series page; evicting the series page would
      // leave the stale derived entry alive (review on #167). Built-in
      // sources have no scraping hooks (they throw UnimplementedError by
      // design), so they always use the plain URL.
      promises.add(_evictChapterList(source: parameter.source, url: url));
    }
    await Future.wait(promises);
  }

  Future<void> _evictChapterList({
    required String source,
    required String url,
  }) async {
    final resolved = _registry.fromName(source);
    var evictUrl = url;
    if (resolved != null && !resolved.builtIn) {
      try {
        evictUrl = await resolved.chaptersUrl(webUrl: url);
      } catch (e) {
        // A failing chaptersUrl script must not break the refresh that
        // follows; the fetch reports that error itself.
        _logBox.log(
          'Failed to resolve the chapter list url to evict',
          extra: {'source': source, 'url': url, 'error': e.toString()},
          name: runtimeType.toString(),
        );
      }
    }
    await _runner.evict(url: evictUrl);
  }

  /// The stored chapters of the manga of [parameter] as one page, in the order
  /// of [parameter]. Asks no source and writes no cache.
  ///
  /// A built-in source keeps only the languages of [parameter], as its requests
  /// do: chapters in more than one language can be stored.
  Future<Pagination<Chapter>> stored({
    required SourceSearchChapterParameter parameter,
  }) async {
    final isBuiltIn = _registry.fromName(parameter.source)?.builtIn ?? false;
    final languages = {
      if (isBuiltIn)
        ...?parameter.parameter.translatedLanguage?.map((e) => e.rawValue),
    };
    final rows = await _chapterDao.search(mangaIds: [parameter.mangaId]);
    final data = sortChapters(
      chapters: [
        for (final row in rows)
          if (row.chapter case final chapter?)
            if (languages.isEmpty ||
                chapter.translatedLanguage == null ||
                languages.contains(chapter.translatedLanguage))
              Chapter.fromDrift(chapter, images: row.images),
      ],
      parameter: parameter.parameter,
    );

    return Pagination(
      data: data,
      page: parameter.parameter.page,
      limit: parameter.parameter.limit,
      total: data.length,
      hasNextPage: false,
    );
  }

  Future<Result<Pagination<Chapter>>> execute({
    required SourceSearchChapterParameter parameter,
    bool useCache = true,
  }) async {
    // The script version is part of the key: after the user saves an edited
    // script the old entry is never read again (issue #115, Review Focus 5).
    final source = _registry.fromName(parameter.source);
    final key = '${parameter.toJsonString()}${source?.cacheVersion ?? ''}';

    try {
      // Issue #206: a source that no longer serves the stored manga's host is
      // never scraped — the stored chapters are the one page the caller gets
      // (an empty page when none are stored), with no sync and no cache write.
      // This runs before the cache read: the banner in the UI explains the
      // empty list, so no stale cache entry may answer instead.
      if (source != null) {
        final storedRaw = await _mangaDao.search(ids: [parameter.mangaId]);
        final storedManga = Manga.fromDatabase(storedRaw.firstOrNull);
        final movedHost = source.movedHostOf(storedManga?.webUrl);

        if (movedHost != null) {
          final data = await stored(parameter: parameter);
          return Success(data.copyWith(sourceUrl: storedManga?.webUrl));
        }
      }

      // A corrupt or partially-written cache file must be treated as a miss
      // (issue #122 sibling, review on #160): without its own try the read
      // would end in an Error instead of a fetch.
      Pagination<Chapter>? cached;
      try {
        final cache = await _searchChapterCacheManager.getFileFromCache(key);
        final file = await cache?.file.readAsString(encoding: utf8);
        cached = file.let((e) {
          return Pagination.fromJsonString(
            e,
            (e) => Chapter.fromJson(e.castOrNull()),
          );
        });
      } catch (e, st) {
        _logBox.log(
          'Corrupt chapter cache treated as a miss',
          extra: {'key': key, 'error': e.toString(), 'stack': st.toString()},
          name: runtimeType.toString(),
        );
        cached = null;
      }

      if (cached != null && useCache) return Success(cached);

      if (source == null) {
        throw DataNotFoundException();
      }

      final data =
          source.builtIn
              ? await _mangadex(
                parameter: parameter.parameter,
                mangaId: parameter.mangaId,
              )
              : await _scrapping(
                mangaId: parameter.mangaId,
                source: source,
                parameter: parameter.parameter,
                useCache: useCache,
              );

      final result = data.copyWith(
        data: await sync(
          dao: _chapterDao,
          values: [
            ...?data.data?.map((e) => e.copyWith(mangaId: parameter.mangaId)),
          ],
          logBox: _logBox,
        ),
      );

      await _searchChapterCacheManager.putFile(
        key,
        key: key,
        utf8.encode(result.toJsonString((e) => e.toJson())),
        fileExtension: 'json',
        maxAge: const Duration(minutes: 30),
      );

      return Success(result);
    } catch (e) {
      return Error(mapNetworkError(e));
    }
  }
}
