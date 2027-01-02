// ChapterDao: chapter + image persistence for the drift database. In addition
// to the aggregate upsert/search/remove operations, it exposes two atomic
// single-statement mutations (last-read advance and scoped image removal) used
// by UpdateChapterUseCase so concurrent reader events cannot clobber each
// other. Usage: inject through core_storage and call the methods by name.
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:uuid/uuid.dart';

import '../database/database.dart';
import '../extension/companion_equality.dart';
import '../extension/non_empty_string_list_extension.dart';
import '../extension/nullable_generic.dart';
import '../extension/value_or_null_extension.dart';
import '../model/chapter_model.dart';
import '../tables/chapter_tables.dart';
import '../tables/file_tables.dart';
import '../tables/image_tables.dart';
import '../util/next_chapter_direction_enum.dart';
import 'image_dao.dart';

part 'chapter_dao.g.dart';

@DriftAccessor(tables: [ChapterTables, ImageTables, FileTables])
class ChapterDao extends DatabaseAccessor<AppDatabase> with _$ChapterDaoMixin {
  ChapterDao(super.db);

  late final ImageDao _imageDao = ImageDao(db);

  JoinedSelectStatement<HasResultSet, dynamic> get _aggregate {
    return select(chapterTables).join([
      leftOuterJoin(
        imageTables,
        imageTables.chapterId.equalsExp(chapterTables.id),
      ),
    ])..orderBy([OrderingTerm.asc(imageTables.order)]);
  }

  List<ChapterModel> _parse(List<TypedResult> rows) {
    final data = <ChapterModel>[];

    final groups = rows.groupListsBy((e) => e.readTableOrNull(chapterTables));

    for (final key in groups.keys.nonNulls) {
      data.add(
        ChapterModel(
          chapter: key,
          images: [
            ...?groups[key]
                ?.map((e) => e.readTableOrNull(imageTables))
                .nonNulls,
          ],
        ),
      );
    }

    return data;
  }

  @visibleForTesting
  Future<List<ChapterModel>> get all => _aggregate.get().then(_parse);

  Future<List<ChapterModel>> search({
    List<String> ids = const [],
    List<String> mangaIds = const [],
    List<String> titles = const [],
    List<String> volumes = const [],
    List<String> chapters = const [],
    List<String> translatedLanguages = const [],
    List<String> scanlationGroups = const [],
    List<String> webUrls = const [],
  }) {
    final filter = [
      chapterTables.id.isIn(ids.nonEmpty.distinct),
      chapterTables.mangaId.isIn(mangaIds.nonEmpty.distinct),
      chapterTables.title.isIn(titles.nonEmpty.distinct),
      chapterTables.volume.isIn(volumes.nonEmpty.distinct),
      chapterTables.chapter.isIn(chapters.nonEmpty.distinct),
      chapterTables.translatedLanguage.isIn(
        translatedLanguages.nonEmpty.distinct,
      ),
      chapterTables.scanlationGroup.isIn(scanlationGroups.nonEmpty.distinct),
      chapterTables.webUrl.isIn(webUrls.nonEmpty.distinct),
    ].fold<Expression<bool>>(const Constant(false), (a, b) => a | b);

    final selector = _aggregate..where(filter);

    return transaction(() => selector.get().then((e) => _parse(e)));
  }

  Future<List<ChapterModel>> remove({
    List<String> ids = const [],
    List<String> mangaIds = const [],
    List<String> titles = const [],
    List<String> volumes = const [],
    List<String> chapters = const [],
    List<String> translatedLanguages = const [],
    List<String> scanlationGroups = const [],
    List<String> webUrls = const [],
  }) {
    Expression<bool> filter($ChapterTablesTable f) {
      return [
        f.id.isIn(ids.nonEmpty.distinct),
        f.mangaId.isIn(mangaIds.nonEmpty.distinct),
        f.title.isIn(titles.nonEmpty.distinct),
        f.volume.isIn(volumes.nonEmpty.distinct),
        f.chapter.isIn(chapters.nonEmpty.distinct),
        f.translatedLanguage.isIn(translatedLanguages.nonEmpty.distinct),
        f.scanlationGroup.isIn(scanlationGroups.nonEmpty.distinct),
        f.webUrl.isIn(webUrls.nonEmpty.distinct),
      ].fold(const Constant(false), (a, b) => a | b);
    }

    final a = delete(chapterTables)..where(filter);
    return transaction(() async {
      // Images are read BEFORE the delete — the v3 FK cascade removes them
      // at the DB level, so they can't be read afterwards.
      final doomed = await search(
        ids: ids,
        mangaIds: mangaIds,
        titles: titles,
        volumes: volumes,
        chapters: chapters,
        translatedLanguages: translatedLanguages,
        scanlationGroups: scanlationGroups,
        webUrls: webUrls,
      );
      final removed = await a.goAndReturn();
      return [
        for (final chapter in removed)
          doomed.firstWhereOrNull(
            (e) => e.chapter?.id == chapter.id,
          ) ??
          ChapterModel(chapter: chapter, images: const []),
      ];
    });
  }

  static const int _chunkSize = 450;

  /// Queries [chapterTables] directly (no image join) in chunks below
  /// SQLite's bind-variable floor, deduplicating matches by row id.
  Future<List<ChapterDrift>> _findExisting({
    required List<String> ids,
    required List<String> webUrls,
  }) async {
    final found = <String, ChapterDrift>{};

    for (var i = 0; i < ids.length; i += _chunkSize) {
      final chunk = ids.sublist(i, (i + _chunkSize).clamp(0, ids.length));
      final rows = await (select(chapterTables)
            ..where((t) => t.id.isIn(chunk)))
          .get();
      for (final row in rows) {
        found[row.id] = row;
      }
    }

    for (var i = 0; i < webUrls.length; i += _chunkSize) {
      final chunk = webUrls.sublist(
        i,
        (i + _chunkSize).clamp(0, webUrls.length),
      );
      final rows = await (select(chapterTables)
            ..where((t) => t.webUrl.isIn(chunk)))
          .get();
      for (final row in rows) {
        found[row.id] = row;
      }
    }

    return found.values.toList();
  }

  /// Queries [chapterTables] by [ids] in chunks and returns them indexed by id.
  Future<Map<String, ChapterDrift>> _findByIds(Iterable<String> ids) async {
    final unique = ids.toSet().toList();
    final found = <String, ChapterDrift>{};

    for (var i = 0; i < unique.length; i += _chunkSize) {
      final chunk = unique.sublist(
        i,
        (i + _chunkSize).clamp(0, unique.length),
      );
      final rows = await (select(chapterTables)
            ..where((t) => t.id.isIn(chunk)))
          .get();
      for (final row in rows) {
        found[row.id] = row;
      }
    }

    return found;
  }

  /// Inserts or updates [values], and returns one model for each entry.
  ///
  /// An entry matches a stored row by id, then by web address. A matched row
  /// keeps its id, so use the returned ids for child rows, not the incoming
  /// ones. A web address that belongs to another row stays with that row. An
  /// entry that changes nothing is not written.
  Future<List<ChapterModel>> adds({
    required Map<ChapterTablesCompanion, List<String>> values,
  }) {
    if (values.isEmpty) return Future.value(const []);

    return transaction(() async {
      final ids = values.keys.map((e) => e.id.valueOrNull).nonNulls.toSet().toList();
      final webUrls = values.keys.map((e) => e.webUrl.valueOrNull).nonNulls.toSet().toList();
      final existingRows = await _findExisting(ids: ids, webUrls: webUrls);

      final byId = <String, ChapterDrift>{
        for (final row in existingRows) row.id: row,
      };
      final byWebUrl = <String, ChapterDrift>{
        for (final row in existingRows)
          if (row.webUrl != null) row.webUrl!: row,
      };

      final now = DateTime.timestamp();
      const uuid = Uuid();
      final slots = <({ChapterDrift? skipped, String? writtenId, List<String> images})>[];
      final toWrite = <ChapterTablesCompanion>[];
      final writtenIds = <String>{};

      for (final incoming in values.entries) {
        final owner = incoming.key.webUrl.valueOrNull?.let(
          (url) => byWebUrl[url],
        );
        final existing =
            incoming.key.id.valueOrNull?.let((id) => byId[id]) ?? owner;
        final ownedByOther = owner != null && owner.id != existing?.id;
        final entry = MapEntry(
          incoming.key.copyWith(
            id: existing?.let((e) => Value(e.id)),
            webUrl: ownedByOther ? const Value.absent() : null,
          ),
          incoming.value,
        );

        if (existing != null &&
            existing.toCompanion(true).shouldUpdate(entry.key) == false) {
          if (writtenIds.contains(existing.id)) {
            slots.add(
              (skipped: null, writtenId: existing.id, images: entry.value),
            );
          } else {
            slots.add((skipped: existing, writtenId: null, images: entry.value));
          }
          continue;
        }

        final oldLastReadAt = existing?.lastReadAt;
        final newLastReadAt = entry.key.lastReadAt.valueOrNull;
        final resolvedId =
            existing?.id ?? entry.key.id.valueOrNull ?? uuid.v4();
        final resolvedTitle = entry.key.title.valueOrNull ?? existing?.title;
        final resolvedMangaId =
            entry.key.mangaId.valueOrNull ?? existing?.mangaId;
        final resolvedVolume = entry.key.volume.valueOrNull ?? existing?.volume;
        final resolvedChapter =
            entry.key.chapter.valueOrNull ?? existing?.chapter;
        final resolvedTranslatedLanguage =
            entry.key.translatedLanguage.valueOrNull ??
            existing?.translatedLanguage;
        final resolvedScanlationGroup =
            entry.key.scanlationGroup.valueOrNull ?? existing?.scanlationGroup;
        final resolvedWebUrl = entry.key.webUrl.valueOrNull ?? existing?.webUrl;
        final resolvedReadableAt =
            entry.key.readableAt.valueOrNull ?? existing?.readableAt;
        final resolvedPublishAt =
            entry.key.publishAt.valueOrNull ?? existing?.publishAt;
        final resolvedLastReadAt =
            (oldLastReadAt != null && newLastReadAt != null)
                ? (oldLastReadAt.isBefore(newLastReadAt)
                    ? newLastReadAt
                    : oldLastReadAt)
                : (newLastReadAt ?? oldLastReadAt);
        final resolvedCreatedAt =
            entry.key.createdAt.valueOrNull ?? existing?.createdAt ?? now;
        final resolvedUpdatedAt =
            entry.key.updatedAt.valueOrNull ?? existing?.updatedAt ?? now;

        final value = entry.key.copyWith(
          id: Value(resolvedId),
          title: Value.absentIfNull(resolvedTitle),
          mangaId: Value.absentIfNull(resolvedMangaId),
          volume: Value.absentIfNull(resolvedVolume),
          chapter: Value.absentIfNull(resolvedChapter),
          translatedLanguage: Value.absentIfNull(resolvedTranslatedLanguage),
          scanlationGroup: Value.absentIfNull(resolvedScanlationGroup),
          webUrl: Value.absentIfNull(resolvedWebUrl),
          readableAt: Value.absentIfNull(resolvedReadableAt),
          publishAt: Value.absentIfNull(resolvedPublishAt),
          lastReadAt: Value.absentIfNull(resolvedLastReadAt),
          createdAt: Value(resolvedCreatedAt),
          updatedAt: Value(resolvedUpdatedAt),
        );

        final snapshot = ChapterDrift(
          createdAt: resolvedCreatedAt,
          updatedAt: resolvedUpdatedAt,
          id: resolvedId,
          mangaId: resolvedMangaId,
          title: resolvedTitle,
          volume: resolvedVolume,
          chapter: resolvedChapter,
          translatedLanguage: resolvedTranslatedLanguage,
          scanlationGroup: resolvedScanlationGroup,
          webUrl: resolvedWebUrl,
          readableAt: resolvedReadableAt,
          publishAt: resolvedPublishAt,
          lastReadAt: resolvedLastReadAt,
        );

        if (existing != null &&
            existing.webUrl != null &&
            existing.webUrl != resolvedWebUrl) {
          byWebUrl.remove(existing.webUrl);
        }

        byId[resolvedId] = snapshot;
        if (resolvedWebUrl != null) byWebUrl[resolvedWebUrl] = snapshot;

        toWrite.add(value);
        writtenIds.add(resolvedId);
        slots.add((skipped: null, writtenId: resolvedId, images: entry.value));
      }

      if (toWrite.isNotEmpty) {
        // DoUpdate, not insertOrReplace: REPLACE would delete the chapter
        // row and cascade its images away (FK ON). Empty target matches any
        // uniqueness violation (id, webUrl, …) as an UPDATE.
        await batch((b) {
          for (final value in toWrite) {
            b.insert(
              chapterTables,
              value,
              onConflict: DoUpdate((_) => value, target: const []),
            );
          }
        });
      }

      final writtenById =
          writtenIds.isEmpty
              ? const <String, ChapterDrift>{}
              : await _findByIds(writtenIds);

      final data = <ChapterModel>[];
      for (final slot in slots) {
        final chapter = slot.skipped ?? writtenById[slot.writtenId];
        if (chapter == null) continue;
        final images =
            slot.images.isEmpty
                ? const <ImageDrift>[]
                : await _imageDao.adds(chapter.id, values: slot.images);
        data.add(ChapterModel(chapter: chapter, images: images));
      }

      return data;
    });
  }

  /// Atomically advances a chapter's last-read timestamp.
  ///
  /// Writes only [chapterTables.lastReadAt]; images and every other column
  /// stay untouched. The `never move backwards` guard lives in the WHERE
  /// clause, so a late reader close cannot undo a newer read. A missing
  /// chapter id is a no-op. Usage: `await updateLastRead(chapterId: id, at:
  /// DateTime.now())`.
  Future<void> updateLastRead({
    required String chapterId,
    required DateTime at,
  }) async {
    final statement = update(chapterTables)
      ..where(
        (t) =>
            t.id.equals(chapterId) &
            (t.lastReadAt.isNull() | t.lastReadAt.isSmallerThanValue(at)),
      );
    await statement.write(ChapterTablesCompanion(lastReadAt: Value(at)));
  }

  /// Deletes only [webUrls] belonging to [chapterId] in one statement.
  ///
  /// The chapter and url filters are AND-ed — unlike [ImageDao.remove], whose
  /// filters are OR-ed and would wipe every image of the chapter — so an
  /// identical url on another chapter survives. An empty [webUrls] returns
  /// without a query and `order` gaps are left as-is (reads only sort).
  /// Usage: `await removeImages(chapterId: id, webUrls: urls)`.
  Future<void> removeImages({
    required String chapterId,
    required List<String> webUrls,
  }) async {
    if (webUrls.isEmpty) return;

    final statement = delete(imageTables)
      ..where(
        (t) => t.chapterId.equals(chapterId) & t.webUrl.isIn(webUrls),
      );
    await statement.go();
  }

  /// Returns up to [count] chapters after or before [chapterId], in reading
  /// order for [direction], so the nearest chapter comes first.
  ///
  /// The result stays in the manga and the language of the open chapter, and
  /// holds one chapter for each number. The group of the open chapter comes
  /// first; if it lacks a number, the lowest id of another group is used, but
  /// if the open chapter has a group, chapters without one rank after all
  /// named groups. The number is the chapter text as SQLite casts it to a
  /// number (`10v2` is 10). An open chapter without a number counts as 0, but
  /// the result never holds a chapter without a number: its text must start
  /// with a digit, because SQLite casts '' and 'Prologue' to 0 too (#362). A
  /// chapter that is not stored or has no manga has no neighbour.
  /// Usage: `await getNeighbourChapters(chapterId: id, count: 1)`.
  Future<List<ChapterModel>> getNeighbourChapters({
    required String chapterId,
    required int count,
    NextChapterDirection direction = NextChapterDirection.next,
  }) async {
    final number = chapterTables.chapter.cast<double>();
    final hasNumber = chapterTables.chapter
        .trim()
        .substr(1, 1)
        .isBetweenValues('0', '9');
    // SQL reads the number of the open chapter too, so both sides agree.
    final a = select(chapterTables).addColumns([number])
      ..where(chapterTables.id.equals(chapterId));
    final open = await a.getSingleOrNull();
    if (open == null) return [];
    final current = open.readTable(chapterTables);
    final value = open.read(number) ?? 0;
    final mId = current.mangaId;

    if (mId == null) return [];

    final isNext = direction == NextChapterDirection.next;
    final ids = <String>[];
    var from = value;
    while (ids.length < count) {
      final query = selectOnly(chapterTables)
        ..addColumns([chapterTables.id, number])
        ..where(
          chapterTables.mangaId.equals(mId) &
              chapterTables.translatedLanguage.equalsNullable(
                current.translatedLanguage,
              ) &
              hasNumber &
              (isNext
                  ? number.isBiggerThanValue(from)
                  : number.isSmallerThanValue(from)),
        )
        ..orderBy([
          OrderingTerm(
            expression: number,
            mode: isNext ? OrderingMode.asc : OrderingMode.desc,
          ),
          // The group of the open chapter first.
          OrderingTerm.desc(
            chapterTables.scanlationGroup.equalsNullable(
              current.scanlationGroup,
            ),
          ),
          OrderingTerm.asc(chapterTables.id),
        ])
        ..limit(1);
      final row = await query.getSingleOrNull();
      if (row == null) break;
      ids.add(row.read(chapterTables.id)!);
      from = row.read(number)!;
    }

    if (ids.isEmpty) return [];

    final models = await (_aggregate..where(chapterTables.id.isIn(ids)))
        .get()
        .then(_parse);
    return models.sortedBy<num>((e) => ids.indexOf(e.chapter!.id));
  }

  /// Selects the ids of chapters that have at least one page and whose every
  /// page is in `file_tables` (matched by web address). A repeated page
  /// address counts once per page because the join multiplies both counts.
  JoinedSelectStatement<$ChapterTablesTable, ChapterDrift>
      _downloadedChapterIdsQuery({String? mangaId, String? chapterId}) {
    final imageCount = imageTables.id.count();
    final fileCount = fileTables.id.count();

    final scope =
        (mangaId == null
            ? const Constant<bool>(true)
            : chapterTables.mangaId.equals(mangaId)) &
        (chapterId == null
            ? const Constant<bool>(true)
            : chapterTables.id.equals(chapterId));

    return selectOnly(chapterTables)
      ..addColumns([chapterTables.id])
      ..join([
        innerJoin(
          imageTables,
          imageTables.chapterId.equalsExp(chapterTables.id),
        ),
        leftOuterJoin(
          fileTables,
          fileTables.webUrl.equalsExp(imageTables.webUrl),
        ),
      ])
      ..where(scope)
      ..groupBy(
        [chapterTables.id],
        having:
            imageCount.isBiggerThanValue(0) & imageCount.equalsExp(fileCount),
      );
  }

  /// True when [chapterId] has pages and all of them are in the image storage.
  Future<bool> isDownloaded({required String chapterId}) async {
    final row = await _downloadedChapterIdsQuery(
      chapterId: chapterId,
    ).getSingleOrNull();
    return row != null;
  }

  /// True when at least one page of [chapterId] is in the image storage.
  Future<bool> hasStoredPage({required String chapterId}) async {
    final query =
        select(imageTables).join([
            innerJoin(
              fileTables,
              fileTables.webUrl.equalsExp(imageTables.webUrl),
            ),
          ])
          ..where(imageTables.chapterId.equals(chapterId))
          ..limit(1);
    return await query.getSingleOrNull() != null;
  }

  /// The ids of the titles that have at least one downloaded chapter (#329).
  Stream<Set<String>> get downloadedMangaIds {
    final query = selectOnly(chapterTables, distinct: true)
      ..addColumns([chapterTables.mangaId])
      ..where(
        chapterTables.mangaId.isNotNull() &
            chapterTables.id.isInQuery(_downloadedChapterIdsQuery()),
      );

    return query.watch().map(
      (rows) => {for (final row in rows) ?row.read(chapterTables.mangaId)},
    );
  }

  Stream<List<ChapterDrift>> listenDownloadedChapterId({
    required String mangaId,
  }) {
    final query = select(chapterTables)
      ..where(
        (t) => t.id.isInQuery(_downloadedChapterIdsQuery(mangaId: mangaId)),
      );

    return query.watch();
  }
}
