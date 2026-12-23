import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import '../database/database.dart';
import '../extension/parse_extension.dart';
import '../model/diagnostic_model.dart';
import '../tables/chapter_tables.dart';
import '../tables/image_tables.dart';
import '../tables/library_tables.dart';
import '../tables/manga_tables.dart';
import '../tables/relationship_tables.dart';
import '../tables/tag_tables.dart';
import 'chapter_dao.dart';

part 'diagnostic_dao.g.dart';

@DriftAccessor(
  tables: [
    LibraryTables,
    MangaTables,
    TagTables,
    RelationshipTables,
    ChapterTables,
    ImageTables,
  ],
  queries: {
    'duplicatedMangaQuery': '''
      SELECT * FROM (
        SELECT *, COUNT(*) OVER (PARTITION BY title, source) as counter 
        FROM manga_tables
      ) 
      WHERE counter > 1
      ORDER BY title, source;
      ''',
    'duplicatedTagQuery': '''
      SELECT * FROM (
        SELECT *, COUNT(*) OVER (PARTITION BY name, source) as counter 
        FROM tag_tables
      ) 
      WHERE counter > 1
      ORDER BY name, source;
      ''',
    'duplicatedChapterQuery': '''
      SELECT
          -- Manga Metadata
          m.id AS manga_id,
          m.title AS manga_title,
          m.source AS manga_source,
          m.web_url AS manga_web_url,
          m.author AS manga_author,
          m.cover_url AS manga_cover_url,
          m.status AS manga_status,
          m.description AS manga_description,
          m.created_at AS manga_created_at,
          m.updated_at AS manga_updated_at,
      
          -- Duplicate Chapter Data
          dupes.id AS chapter_id,
          dupes.chapter AS chapter_number,
          dupes.title AS chapter_title,
          dupes.webUrl AS chapter_web_url,
          dupes.created_at AS chapter_created_at,
          dupes.updated_at AS chapter_updated_at,
          dupes.readable_at AS chapter_readable_at,
          dupes.publish_at AS chapter_publish_at,
          dupes.last_read_at AS chapter_last_read_at,
          dupes.volume AS chapter_volume,
          dupes.translated_language AS chapter_translated_language,
          dupes.scanlation_group AS chapter_scanlation_group,
          
          -- Diagnostic Info
          dupes.counter AS total_duplicates_found
      FROM (
          SELECT *, COUNT(*) OVER (
              PARTITION BY manga_id, volume, chapter, translated_language,
                  scanlation_group
          ) as counter
          FROM chapter_tables
          WHERE chapter IS NOT NULL AND chapter <> ''
      ) AS dupes
      JOIN manga_tables m ON m.id = dupes.manga_id
      WHERE dupes.counter > 1
      ORDER BY m.source, m.title, CAST(dupes.chapter AS REAL), dupes.created_at DESC;
      ''',
    'chapterGapQuery': '''
      SELECT 
          m.*, 
          gaps.gap_starts_after, 
          gaps.gap_ends_at,
          (gaps.next_val - gaps.current_val - 1) AS missing_count_estimate
      FROM (
          SELECT 
              manga_id, 
              chapter AS gap_starts_after, 
              next_chapter_num AS gap_ends_at,
              current_val,
              next_val
          FROM (
              SELECT 
                  manga_id, 
                  chapter, 
                  CAST(chapter AS REAL) AS current_val,
                  LEAD(CAST(chapter AS REAL)) OVER (
                      PARTITION BY manga_id 
                      ORDER BY CAST(chapter AS REAL) ASC
                  ) AS next_val,
                  LEAD(chapter) OVER (
                      PARTITION BY manga_id 
                      ORDER BY CAST(chapter AS REAL) ASC
                  ) AS next_chapter_num
              FROM chapter_tables
              WHERE manga_id IN (SELECT manga_id FROM library_tables)
          ) AS sequence
          WHERE (next_val - current_val) > 1.1
      ) AS gaps
      JOIN manga_tables m ON m.id = gaps.manga_id
      ORDER BY m.title ASC;
    ''',
  },
)
class DiagnosticDao extends DatabaseAccessor<AppDatabase>
    with _$DiagnosticDaoMixin {
  DiagnosticDao(super.db);

  JoinedSelectStatement<HasResultSet, dynamic> get orphanChapterQuery {
    final selector = select(chapterTables).join([
      leftOuterJoin(
        mangaTables,
        mangaTables.id.equalsExp(chapterTables.mangaId),
      ),
    ]);

    return selector..where(mangaTables.id.isNull());
  }

  JoinedSelectStatement<HasResultSet, dynamic> get orphanImageQuery {
    final selector = select(imageTables).join([
      leftOuterJoin(
        chapterTables,
        chapterTables.id.equalsExp(imageTables.chapterId),
      ),
    ]);

    return selector..where(chapterTables.id.isNull());
  }

  List<ChapterDrift> _parseOrphanChapter(List<TypedResult> result) {
    return [...result.map((e) => e.readTableOrNull(chapterTables)).nonNulls];
  }

  List<ImageDrift> _parseOrphanImage(List<TypedResult> result) {
    return [...result.map((e) => e.readTableOrNull(imageTables)).nonNulls];
  }

  Stream<Map<DuplicatedMangaKey, List<MangaDrift>>> get duplicateMangaStream {
    return duplicatedMangaQuery().watch().map((e) => e.parse());
  }

  Future<Map<DuplicatedMangaKey, List<MangaDrift>>> get duplicateManga async {
    return duplicatedMangaQuery().get().then((e) => e.parse());
  }

  Stream<Map<DuplicatedChapterKey, List<ChapterDrift>>>
  get duplicateChapterStream {
    return duplicatedChapterQuery().watch().map((e) => e.parse());
  }

  Future<Map<DuplicatedChapterKey, List<ChapterDrift>>> get duplicateChapter {
    return duplicatedChapterQuery().get().then((e) => e.parse());
  }

  Stream<Map<DuplicatedTagKey, List<TagDrift>>> get duplicateTagStream {
    return duplicatedTagQuery().watch().map((e) => e.parse());
  }

  Future<Map<DuplicatedTagKey, List<TagDrift>>> get duplicateTag {
    return duplicatedTagQuery().get().then((e) => e.parse());
  }

  Stream<List<ChapterDrift>> get orphanChapterStream {
    return orphanChapterQuery.watch().map(_parseOrphanChapter);
  }

  Future<List<ChapterDrift>> get orphanChapter {
    return orphanChapterQuery.get().then(_parseOrphanChapter);
  }

  Stream<List<ImageDrift>> get orphanImageStream {
    return orphanImageQuery.watch().map(_parseOrphanImage);
  }

  Future<List<ImageDrift>> get orphanImage {
    return orphanImageQuery.get().then(_parseOrphanImage);
  }

  Stream<List<IncompleteManga>> get chapterGapStream {
    return chapterGapQuery().watch().map((e) => e.parse());
  }

  Future<List<IncompleteManga>> get chapterGap {
    return chapterGapQuery().get().then((e) => e.parse());
  }

  /// The number of rows that [cleanup] would delete now.
  Future<DiagnosticCleanupSummary> get cleanupSummary {
    return transaction(() async {
      final chapters = await duplicateChapter;
      final tags = await duplicateTag;

      return DiagnosticCleanupSummary(
        duplicateChapters: chapters.values.map((e) => e.length - 1).sum,
        duplicateTags: tags.values.map((e) => e.length - 1).sum,
        orphanChapters: (await orphanChapter).length,
        orphanImages: (await orphanImage).length,
      );
    });
  }

  /// Deletes the extra copy of each duplicate tag and chapter, then the
  /// chapters without a manga and the images without a chapter.
  ///
  /// Manga are never deleted, and stored files stay because another chapter
  /// can use the same address. Show [cleanupSummary] to the user before this.
  Future<void> cleanup() {
    return transaction(() async {
      for (final copies in (await duplicateTag).values) {
        await _mergeTags(copies);
      }

      for (final copies in (await duplicateChapter).values) {
        await _mergeChapters(copies);
      }

      await _deleteChapters([...(await orphanChapter).map((e) => e.id)]);

      // Read last: the images of the deleted chapters are gone by cascade.
      final images = [...(await orphanImage).map((e) => e.id)];
      for (final ids in images.slices(450)) {
        await (delete(imageTables)..where((t) => t.id.isIn(ids))).go();
      }
    });
  }

  /// Keeps the tag that has a `tag_id` (then the lowest id), moves the manga
  /// links of the other [copies] to it and deletes them.
  Future<void> _mergeTags(List<TagDrift> copies) async {
    final sorted = copies.sorted((a, b) {
      if ((a.tagId == null) != (b.tagId == null)) {
        return a.tagId == null ? 1 : -1;
      }
      return a.id.compareTo(b.id);
    });
    final best = sorted.first.id;

    for (final ids in sorted.skip(1).map((e) => e.id).slices(450)) {
      // The join skips links to a missing manga: copying one breaks the FK.
      final links = await (select(relationshipTables).join([
        innerJoin(
          mangaTables,
          mangaTables.id.equalsExp(relationshipTables.mangaId),
        ),
      ])..where(relationshipTables.tagId.isIn(ids))).get();

      for (final link in links) {
        await into(relationshipTables).insert(
          link
              .readTable(relationshipTables)
              .toCompanion(true)
              .copyWith(tagId: Value(best)),
          mode: InsertMode.insertOrIgnore,
        );
      }

      await (delete(tagTables)..where((t) => t.id.isIn(ids))).go();
    }
  }

  /// Keeps the best of [copies]: most pages, then latest read date, newest
  /// `updated_at` and lowest id. It takes the latest read date of all copies.
  Future<void> _mergeChapters(List<ChapterDrift> copies) async {
    final pages = <String, int>{};
    final count = imageTables.id.count();

    for (final ids in copies.map((e) => e.id).slices(450)) {
      final query =
          selectOnly(imageTables)
            ..addColumns([imageTables.chapterId, count])
            ..where(imageTables.chapterId.isIn(ids))
            ..groupBy([imageTables.chapterId]);

      for (final row in await query.get()) {
        pages[row.read(imageTables.chapterId)!] = row.read(count)!;
      }
    }

    final never = DateTime.fromMillisecondsSinceEpoch(0);
    final sorted = copies.sorted((a, b) {
      var order = (pages[b.id] ?? 0).compareTo(pages[a.id] ?? 0);
      if (order != 0) return order;
      order = (b.lastReadAt ?? never).compareTo(a.lastReadAt ?? never);
      if (order != 0) return order;
      order = b.updatedAt.compareTo(a.updatedAt);
      if (order != 0) return order;
      return a.id.compareTo(b.id);
    });

    final latest = copies.map((e) => e.lastReadAt).nonNulls.maxOrNull;
    if (latest != null) {
      // Writes only when [latest] is newer than the kept value.
      await ChapterDao(
        attachedDatabase,
      ).updateLastRead(chapterId: sorted.first.id, at: latest);
    }

    await _deleteChapters([...sorted.skip(1).map((e) => e.id)]);
  }

  Future<void> _deleteChapters(List<String> values) async {
    for (final ids in values.slices(450)) {
      await (delete(chapterTables)..where((t) => t.id.isIn(ids))).go();
    }
  }
}
