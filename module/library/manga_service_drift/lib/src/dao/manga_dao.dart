import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';

import '../database/database.dart';
import '../extension/companion_equality.dart';
import '../extension/non_empty_string_list_extension.dart';
import '../extension/nullable_generic.dart';
import '../extension/value_or_null_extension.dart';
import '../model/manga_model.dart';
import '../tables/manga_tables.dart';
import '../tables/relationship_tables.dart';
import '../tables/tag_tables.dart';
import '../util/normalized_host.dart';
import 'chapter_dao.dart';
import 'file_dao.dart';
import 'image_dao.dart';
import 'tag_dao.dart';

part 'manga_dao.g.dart';

@DriftAccessor(tables: [MangaTables, TagTables, RelationshipTables])
class MangaDao extends DatabaseAccessor<AppDatabase> with _$MangaDaoMixin {
  MangaDao(super.db);

  late final TagDao _tagDao = TagDao(db);
  late final ChapterDao _chapterDao = ChapterDao(db);
  late final FileDao _fileDao = FileDao(db);
  late final ImageDao _imageDao = ImageDao(db);

  JoinedSelectStatement<HasResultSet, dynamic> get _aggregate {
    return select(mangaTables).join([
      leftOuterJoin(
        relationshipTables,
        relationshipTables.mangaId.equalsExp(mangaTables.id),
      ),
      leftOuterJoin(
        tagTables,
        relationshipTables.tagId.equalsExp(tagTables.id),
      ),
    ]);
  }

  List<MangaModel> _parse(List<TypedResult> rows) {
    final data = <MangaModel>[];

    final groups = rows.groupListsBy((e) => e.readTableOrNull(mangaTables));

    for (final key in groups.keys.nonNulls) {
      data.add(
        MangaModel(
          manga: key,
          tags: [
            ...?groups[key]?.map((e) => e.readTableOrNull(tagTables)).nonNulls,
          ],
        ),
      );
    }

    return data;
  }

  @visibleForTesting
  Future<List<MangaModel>> get all => _aggregate.get().then(_parse);

  Future<List<MangaModel>> search({
    List<String> ids = const [],
    List<String> titles = const [],
    List<String> coverUrls = const [],
    List<String> authors = const [],
    List<String> statuses = const [],
    List<String> descriptions = const [],
    List<String> webUrls = const [],
    List<String> sources = const [],
    List<String> tags = const [],
  }) {
    final filter = [
      mangaTables.id.isIn(ids.nonEmpty.distinct),
      mangaTables.title.isIn(titles.nonEmpty.distinct),
      mangaTables.coverUrl.isIn(coverUrls.nonEmpty.distinct),
      mangaTables.author.isIn(authors.nonEmpty.distinct),
      mangaTables.status.isIn(statuses.nonEmpty.distinct),
      mangaTables.description.isIn(descriptions.nonEmpty.distinct),
      mangaTables.webUrl.isIn(webUrls.nonEmpty.distinct),
      mangaTables.source.isIn(sources.nonEmpty.distinct),
      tagTables.name.isIn(tags.nonEmpty.distinct),
    ].fold<Expression<bool>>(const Constant(false), (a, b) => a | b);

    final selector = _aggregate..where(filter);

    return transaction(() => selector.get().then((e) => _parse(e)));
  }

  Future<List<MangaModel>> remove({
    List<String> ids = const [],
    List<String> titles = const [],
    List<String> coverUrls = const [],
    List<String> authors = const [],
    List<String> statuses = const [],
    List<String> descriptions = const [],
    List<String> webUrls = const [],
    List<String> sources = const [],
  }) {
    Expression<bool> filter($MangaTablesTable f) {
      return [
        f.id.isIn(ids.nonEmpty.distinct),
        f.title.isIn(titles.nonEmpty.distinct),
        f.coverUrl.isIn(coverUrls.nonEmpty.distinct),
        f.author.isIn(authors.nonEmpty.distinct),
        f.status.isIn(statuses.nonEmpty.distinct),
        f.description.isIn(descriptions.nonEmpty.distinct),
        f.webUrl.isIn(webUrls.nonEmpty.distinct),
        f.source.isIn(sources.nonEmpty.distinct),
      ].fold(const Constant(false), (a, b) => a | b);
    }

    final selector = delete(mangaTables)..where(filter);

    return transaction(() async {
      final olds = await search(
        ids: ids,
        titles: titles,
        coverUrls: coverUrls,
        authors: authors,
        statuses: statuses,
        descriptions: descriptions,
        webUrls: webUrls,
        sources: sources,
      );

      // Collect children BEFORE the delete: the v3 FK cascades
      // (chapter → image, relationship, library) remove those rows at the
      // DB level, so they can't be read afterwards. file_tables has no FK
      // (webUrl-keyed) and stays app-managed.
      final chapters = await _chapterDao.search(
        mangaIds: [for (final e in olds) e.manga?.id].nonNulls.toList(),
      );
      final removedMangaIds = [
        for (final e in olds) e.manga?.id,
      ].nonNulls.toSet();

      final results = await selector.goAndReturn();

      final data = <MangaModel>[];
      for (final result in results) {
        final old = olds.firstWhereOrNull((e) => e.manga?.id == result.id);
        data.add(MangaModel(manga: result, tags: [...?old?.tags]));
      }

      final imageUrls = {
        for (final chapter in chapters)
          if (removedMangaIds.contains(chapter.chapter?.mangaId))
            ...chapter.images.map((e) => e.webUrl),
      };
      // Another chapter can use the same image address: keep its file record.
      final shared = <String>{};
      for (final slice in imageUrls.slices(450)) {
        final images = await _imageDao.search(webUrls: slice);
        shared.addAll(images.map((e) => e.webUrl));
      }

      await _fileDao.remove(webUrls: [...imageUrls.difference(shared)]);

      return data;
    });
  }

  /// Inserts or updates [values], and returns one model for each entry.
  ///
  /// An entry matches a stored row by id, then by web address. An entry without
  /// an id also matches by title and source, on the same host, but not a row
  /// whose web address is in [values] too: that is another manga with the same
  /// name. A matched row keeps its id, so use the returned ids for child rows,
  /// not the incoming ones. A web address that belongs to another row stays
  /// with that row. An entry that changes nothing is not written.
  ///
  /// Set [tagsComplete] when each list holds all genres of its title, as on a
  /// detail page: a genre that is not in the list is then removed, and the
  /// order becomes that of the list. An empty list removes nothing, because a
  /// source that can no longer read the genres also gives one. Without
  /// [tagsComplete], the stored genres keep their order and new ones follow.
  Future<List<MangaModel>> adds({
    required Map<MangaTablesCompanion, List<String>> values,
    bool tagsComplete = false,
  }) {
    return transaction(() async {
      final mangas = await search(
        ids: [...values.keys.map((e) => e.id.valueOrNull).nonNulls],
        webUrls: [...values.keys.map((e) => e.webUrl.valueOrNull).nonNulls],
        titles: [
          for (final key in values.keys)
            if (key.id.valueOrNull == null) ?key.title.valueOrNull,
        ],
      );
      final byId = {for (final e in mangas) ?e.manga?.id: e};
      final byWebUrl = {for (final e in mangas) ?e.manga?.webUrl: e};
      final writtenIds = <String>{};
      final incomingWebUrls = {
        for (final key in values.keys) ?key.webUrl.valueOrNull,
      };

      final data = <MangaModel>[];

      for (final incoming in values.entries) {
        final owner = incoming.key.webUrl.valueOrNull?.let(
          (webUrl) => byWebUrl[webUrl],
        );
        // The title is only a hint for rows without an id: two Manga Dex
        // titles can have the same name (#262). A row whose address is in
        // this call belongs to that entry, not to a namesake.
        //
        // Issue #206: the title+source fallback must not relink a user's
        // saved manga to a result scraped from another host (a moved
        // source). Match only when one side has no host (legacy rows) or
        // both normalise to the same host; cross-host results insert a
        // separate manga row instead.
        final byTitleAndSource =
            incoming.key.id.valueOrNull != null
                ? null
                : incoming.key.title.valueOrNull?.let(
                  (title) => incoming.key.source.valueOrNull.let(
                    (source) => byId.values.firstWhereOrNull(
                      (e) =>
                          !writtenIds.contains(e.manga?.id) &&
                          !incomingWebUrls.contains(e.manga?.webUrl) &&
                          e.manga?.title == title &&
                          e.manga?.source == source &&
                          _sameHost(
                            e.manga?.webUrl,
                            incoming.key.webUrl.valueOrNull,
                          ),
                    ),
                  ),
                );

        final manga =
            incoming.key.id.valueOrNull?.let((id) => byId[id]) ??
            owner ??
            byTitleAndSource;
        final existing = manga?.manga;
        final ownedByOther = owner != null && owner.manga?.id != existing?.id;
        final entry = MapEntry(
          incoming.key.copyWith(
            id: existing?.let((e) => Value(e.id)),
            webUrl: ownedByOther ? const Value.absent() : null,
          ),
          incoming.value,
        );
        final given = _genreNames(entry.value);
        final tags = [
          ...{
            if (!tagsComplete || given.isEmpty)
              ..._genreNames([...?manga?.tags.map((e) => e.name)]),
            ...given,
          },
        ];

        if (existing != null &&
            !existing.toCompanion(true).shouldUpdate(entry.key)) {
          final model = MangaModel(
            manga: existing,
            tags: await _linkTags(
              manga: existing,
              stored: manga?.tags,
              names: tags,
            ),
          );
          byId[existing.id] = model;
          existing.webUrl?.let((webUrl) => byWebUrl[webUrl] = model);
          data.add(model);

          continue;
        }

        final value = entry.key.copyWith(
          id: Value.absentIfNull(existing?.id ?? entry.key.id.valueOrNull),
          title: Value.absentIfNull(
            entry.key.title.valueOrNull ?? manga?.manga?.title,
          ),
          coverUrl: Value.absentIfNull(
            entry.key.coverUrl.valueOrNull ?? manga?.manga?.coverUrl,
          ),
          author: Value.absentIfNull(
            entry.key.author.valueOrNull ?? manga?.manga?.author,
          ),
          artist: Value.absentIfNull(
            entry.key.artist.valueOrNull ?? manga?.manga?.artist,
          ),
          status: Value.absentIfNull(
            entry.key.status.valueOrNull ?? manga?.manga?.status,
          ),
          description: Value.absentIfNull(
            entry.key.description.valueOrNull ?? manga?.manga?.description,
          ),
          webUrl: Value.absentIfNull(
            entry.key.webUrl.valueOrNull ?? manga?.manga?.webUrl,
          ),
          source: Value.absentIfNull(
            entry.key.source.valueOrNull ?? manga?.manga?.source,
          ),
          createdAt: Value.absentIfNull(
            entry.key.createdAt.valueOrNull ?? manga?.manga?.createdAt,
          ),
          updatedAt: Value.absentIfNull(
            entry.key.updatedAt.valueOrNull ?? manga?.manga?.updatedAt,
          ),
        );

        // DoUpdate, not insertOrReplace: with FK cascades ON, REPLACE
        // deletes the conflicting row first and cascades every child away
        // (chapters, library membership, tag relationships). An empty
        // target lets any uniqueness violation (id, webUrl, …) resolve
        // into an UPDATE — no row is ever deleted.
        final result = await into(mangaTables).insertReturning(
          value,
          onConflict: DoUpdate((_) => value, target: const []),
        );

        final model = MangaModel(
          manga: result,
          tags: await _linkTags(
            manga: result,
            stored: manga?.tags,
            names: tags,
          ),
        );
        writtenIds.add(result.id);
        byId[result.id] = model;
        byWebUrl.remove(existing?.webUrl);
        result.webUrl?.let((webUrl) => byWebUrl[webUrl] = model);
        data.add(model);
      }

      return data;
    });
  }

  /// Links [manga] to the genres [names], in this order, and returns them.
  ///
  /// Writes nothing when the [stored] genres are already these, from the source
  /// of [manga]. The order of the links is the order of the genres (#327).
  Future<List<TagDrift>> _linkTags({
    required MangaDrift manga,
    required List<TagDrift>? stored,
    required List<String> names,
  }) async {
    final isLinked =
        stored != null &&
        stored.every((e) => e.source == manga.source) &&
        const ListEquality<String>().equals([
          ...stored.map((e) => e.name),
        ], names);
    if (isLinked) return stored;

    return _tagDao.reattach(
      mangaId: manga.id,
      source: manga.source,
      values: names,
    );
  }
}

/// The usable genre names of [names].
///
/// Older scripts, and a user's copy of one, give "Action,": the comma goes, so
/// that both names join and the sync repairs the title (#325). A name without
/// text is no genre, so a list of these counts as empty (#327).
List<String> _genreNames(List<String> names) {
  return [
    for (final name in names.map((e) => e.replaceFirst(RegExp(r',$'), '')))
      if (name.trim().isNotEmpty) name,
  ];
}

/// Issue #206: whether [stored] and [incoming] may be treated as the same
/// manga by MangaDao's title+source fallback. True when either side has no
/// normalisable host (legacy rows, null webUrl) or both hosts are equal
/// after `normalizedHostOf` — never true across different hosts.
bool _sameHost(String? stored, String? incoming) {
  final storedHost = normalizedHostOf(stored);
  final incomingHost = normalizedHostOf(incoming);

  return storedHost == null ||
      incomingHost == null ||
      storedHost == incomingHost;
}
