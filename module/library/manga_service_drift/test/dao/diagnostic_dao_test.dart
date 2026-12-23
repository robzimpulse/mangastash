import 'package:drift/drift.dart' show Table, TableInfo;
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';

void main() {
  late AppDatabase db;
  late DiagnosticDao dao;
  late LibraryDao libraryDao;

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    dao = DiagnosticDao(db);
    libraryDao = LibraryDao(db);
  });

  tearDown(() => db.close());

  group('Diagnostic Dao Test', () {
    tearDown(() => db.clear());

    test('duplicateManga', () async {
      final manga1 = MangaTablesCompanion(
        id: const Value('m1'),
        title: const Value('Dup'),
        source: const Value('src1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      final manga2 = MangaTablesCompanion(
        id: const Value('m2'),
        title: const Value('Dup'),
        source: const Value('src1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      
      await db.into(db.mangaTables).insert(manga1);
      await db.into(db.mangaTables).insert(manga2);

      final result1 = await dao.duplicateMangaStream.first;
      expect(result1.isNotEmpty, isTrue);
      
      final result2 = await dao.duplicateManga;
      expect(result2.isNotEmpty, isTrue);
    });

    test('duplicateChapter', () async {
      final manga = MangaTablesCompanion(
        id: const Value('m1'),
        title: const Value('Test'),
        source: const Value('src'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.mangaTables).insert(manga);

      final c1 = ChapterTablesCompanion(
        id: const Value('c1'),
        mangaId: const Value('m1'),
        chapter: const Value('1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      final c2 = ChapterTablesCompanion(
        id: const Value('c2'),
        mangaId: const Value('m1'),
        chapter: const Value('1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.chapterTables).insert(c1);
      await db.into(db.chapterTables).insert(c2);

      final result1 = await dao.duplicateChapterStream.first;
      expect(result1.isNotEmpty, isTrue);
      
      final result2 = await dao.duplicateChapter;
      expect(result2.isNotEmpty, isTrue);
    });

    test('duplicateTag', () async {
      // v6 enforces (source, name) per source; NULL-source rows are the
      // duplicates the diagnostic can still find (NULLs never collide).
      final t1 = TagTablesCompanion(
        id: const Value(1),
        tagId: const Value('dup_tag_1'),
        name: const Value('Name'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      final t2 = TagTablesCompanion(
        id: const Value(2),
        tagId: const Value('dup_tag_2'),
        name: const Value('Name'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.tagTables).insert(t1);
      await db.into(db.tagTables).insert(t2);

      final result1 = await dao.duplicateTagStream.first;
      expect(result1.isNotEmpty, isTrue);
      
      final result2 = await dao.duplicateTag;
      expect(result2.isNotEmpty, isTrue);
    });

    test('orphanChapter', () async {
      // v3 FKs prevent orphans through normal writes; a dirty restored
      // file (raw swap, bypassing drift) can still hold them, which is
      // what this diagnostic watches for. Seed one with the pragma off.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      final c1 = ChapterTablesCompanion(
        id: const Value('c1'),
        mangaId: const Value('m1_missing'),
        chapter: const Value('1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.chapterTables).insert(c1);
      await db.customStatement('PRAGMA foreign_keys = ON');

      final result1 = await dao.orphanChapterStream.first;
      expect(result1.length, 1);

      final result2 = await dao.orphanChapter;
      expect(result2.length, 1);
    });

    test('orphanImage', () async {
      // See orphanChapter for why the pragma is toggled.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      final i1 = ImageTablesCompanion(
        id: const Value('i1'),
        chapterId: const Value('c1_missing'),
        webUrl: const Value('url'),
        order: const Value(1),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.imageTables).insert(i1);
      await db.customStatement('PRAGMA foreign_keys = ON');

      final result1 = await dao.orphanImageStream.first;
      expect(result1.length, 1);

      final result2 = await dao.orphanImage;
      expect(result2.length, 1);
    });

    test('chapterGap', () async {
      final m1 = MangaTablesCompanion(
        id: const Value('m1'),
        title: const Value('Title'),
        source: const Value('src'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.mangaTables).insert(m1);
      await libraryDao.add('m1'); // Must be in library

      final c1 = ChapterTablesCompanion(
        id: const Value('c1'),
        mangaId: const Value('m1'),
        chapter: const Value('1'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      // Gap! Next is 3
      final c3 = ChapterTablesCompanion(
        id: const Value('c3'),
        mangaId: const Value('m1'),
        chapter: const Value('3'),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      );
      await db.into(db.chapterTables).insert(c1);
      await db.into(db.chapterTables).insert(c3);

      final result1 = await dao.chapterGapStream.first;
      expect(result1.isNotEmpty, isTrue);
      
      final result2 = await dao.chapterGap;
      expect(result2.isNotEmpty, isTrue);
    });

    Future<void> addManga(String id, {String? title}) {
      return db
          .into(db.mangaTables)
          .insert(
            MangaTablesCompanion.insert(
              id: Value(id),
              title: Value(title ?? id),
              source: const Value('src'),
            ),
          );
    }

    ChapterTablesCompanion chapterRow(
      String id, {
      String? mangaId = 'm1',
      String? chapter = '1',
      String? volume,
      String? language,
      String? group,
      DateTime? lastReadAt,
      DateTime? updatedAt,
    }) {
      return ChapterTablesCompanion.insert(
        id: Value(id),
        mangaId: Value(mangaId),
        chapter: Value(chapter),
        volume: Value(volume),
        translatedLanguage: Value(language),
        scanlationGroup: Value(group),
        lastReadAt: Value(lastReadAt),
        updatedAt: Value(updatedAt ?? DateTime(2026)),
      );
    }

    Future<void> addImage(String id, String chapterId, {int order = 0}) {
      return db
          .into(db.imageTables)
          .insert(
            ImageTablesCompanion.insert(
              id: Value(id),
              chapterId: chapterId,
              webUrl: 'url-$id',
              order: order,
            ),
          );
    }

    Future<void> addTag(
      int id, {
      String name = 'T',
      String? tagId,
      String? source,
    }) {
      return db
          .into(db.tagTables)
          .insert(
            TagTablesCompanion.insert(
              id: Value(id),
              tagId: Value(tagId),
              name: name,
              source: Value(source),
            ),
          );
    }

    Future<void> link(int tagId, String mangaId) {
      return db
          .into(db.relationshipTables)
          .insert(
            RelationshipTablesCompanion.insert(tagId: tagId, mangaId: mangaId),
          );
    }

    Future<List<String>> chapterIds() async {
      final rows = await db.select(db.chapterTables).get();
      return [...rows.map((e) => e.id)]..sort();
    }

    Future<int> countOf(TableInfo<Table, dynamic> table) async {
      return (await db.select(table).get()).length;
    }

    test('only true copies are duplicate chapters', () async {
      await addManga('m1');
      for (final row in [
        chapterRow('a', volume: '1', language: 'en', group: 'g'),
        chapterRow('b', volume: '2', language: 'en', group: 'g'),
        chapterRow('c', volume: '1', language: 'id', group: 'g'),
        chapterRow('d', volume: '1', language: 'en', group: 'h'),
        chapterRow('e', chapter: null),
        chapterRow('f', chapter: null),
        chapterRow('g', chapter: ''),
        chapterRow('h', chapter: ''),
        chapterRow('i', mangaId: null, chapter: '9'),
        chapterRow('j', mangaId: null, chapter: '9'),
      ]) {
        await db.into(db.chapterTables).insert(row);
      }

      expect(await dao.duplicateChapter, isEmpty);

      await db.into(db.chapterTables).insert(chapterRow('k', chapter: '2'));
      await db.into(db.chapterTables).insert(chapterRow('l', chapter: '2'));

      final result = await dao.duplicateChapter;
      expect(result.length, 1);
      expect(result.values.single.map((e) => e.id), unorderedEquals(['k', 'l']));
    });

    Future<ChapterDrift> onlyChapter() {
      return db.select(db.chapterTables).getSingle();
    }

    test('cleanup keeps the chapter with the most pages', () async {
      final today = DateTime(2026, 3, 2);
      await addManga('m1');
      await db
          .into(db.chapterTables)
          .insert(chapterRow('c1', lastReadAt: today));
      await db
          .into(db.chapterTables)
          .insert(chapterRow('c2', lastReadAt: DateTime(2026, 3, 1)));
      await addImage('i1', 'c1');
      for (var i = 0; i < 3; i++) {
        await addImage('p$i', 'c2', order: i);
      }

      await dao.cleanup();

      final kept = await onlyChapter();
      expect(kept.id, 'c2');
      expect(kept.lastReadAt, today);
      expect(await countOf(db.imageTables), 3);
    });

    test('a tie on pages goes to the latest read date', () async {
      await addManga('m1');
      await db.into(db.chapterTables).insert(chapterRow('a'));
      await db
          .into(db.chapterTables)
          .insert(chapterRow('b', lastReadAt: DateTime(2026, 2)));
      await db
          .into(db.chapterTables)
          .insert(
            chapterRow(
              'c',
              lastReadAt: DateTime(2026, 3),
              updatedAt: DateTime(2025),
            ),
          );

      await dao.cleanup();

      expect((await onlyChapter()).id, 'c');
    });

    test('a tie on the read date goes to the newest updated_at', () async {
      await addManga('m1');
      await db.into(db.chapterTables).insert(chapterRow('a'));
      await db
          .into(db.chapterTables)
          .insert(chapterRow('b', updatedAt: DateTime(2026, 2)));

      await dao.cleanup();

      expect((await onlyChapter()).id, 'b');
    });

    test('a full tie goes to the lowest id', () async {
      await addManga('m1');
      await db.into(db.chapterTables).insert(chapterRow('b'));
      await db.into(db.chapterTables).insert(chapterRow('a'));

      await dao.cleanup();

      expect((await onlyChapter()).id, 'a');
    });

    test('cleanup does not rewrite an up to date read date', () async {
      await addManga('m1');
      await db
          .into(db.chapterTables)
          .insert(chapterRow('a', lastReadAt: DateTime(2026, 3)));
      await db
          .into(db.chapterTables)
          .insert(chapterRow('b', lastReadAt: DateTime(2026, 2)));
      await addImage('i1', 'a');
      await db.customStatement('CREATE TABLE writes (id TEXT)');
      await db.customStatement(
        'CREATE TRIGGER log_writes AFTER UPDATE ON chapter_tables '
        'BEGIN INSERT INTO writes VALUES (new.id); END',
      );

      await dao.cleanup();

      expect((await onlyChapter()).lastReadAt, DateTime(2026, 3));
      expect(await db.customSelect('SELECT * FROM writes').get(), isEmpty);
      await db.customStatement('DROP TRIGGER log_writes');
      await db.customStatement('DROP TABLE writes');
    });

    test('cleanup keeps tag links', () async {
      for (final id in ['m1', 'm2', 'm3']) {
        await addManga(id);
      }
      await addTag(1);
      await addTag(2, tagId: 'slug');
      await link(1, 'm1');
      await link(2, 'm2');
      await link(1, 'm3');
      await link(2, 'm3');

      await dao.cleanup();

      expect((await db.select(db.tagTables).get()).map((e) => e.id), [2]);
      final links = await db.select(db.relationshipTables).get();
      expect(
        links.map((e) => (e.tagId, e.mangaId)),
        unorderedEquals([(2, 'm1'), (2, 'm2'), (2, 'm3')]),
      );
    });

    test('cleanup keeps the same tag of two sources', () async {
      await addManga('m1');
      await addManga('m2');
      await addTag(1, name: 'Action', source: 'A');
      await addTag(2, name: 'Action', source: 'B');
      await link(1, 'm1');
      await link(2, 'm2');

      await dao.cleanup();

      final tags = await db.select(db.tagTables).get();
      expect(
        tags.map((e) => (e.id, e.source)),
        unorderedEquals([(1, 'A'), (2, 'B')]),
      );
      final links = await db.select(db.relationshipTables).get();
      expect(
        links.map((e) => (e.tagId, e.mangaId)),
        unorderedEquals([(1, 'm1'), (2, 'm2')]),
      );
    });

    test('cleanup never deletes manga', () async {
      await addManga('m1', title: 'Same');
      await addManga('m2', title: 'Same');
      await libraryDao.add('m1');
      await db.into(db.chapterTables).insert(chapterRow('a'));
      await db.into(db.chapterTables).insert(chapterRow('b', mangaId: 'm2'));

      await dao.cleanup();

      expect(await countOf(db.mangaTables), 2);
      expect(await countOf(db.libraryTables), 1);
      expect(await chapterIds(), ['a', 'b']);
    });

    test('cleanup deletes more than 450 copies', () async {
      await addManga('m1');
      await db.batch((batch) {
        batch.insertAll(db.chapterTables, [
          for (var i = 0; i < 1000; i++) chapterRow('c$i'),
        ]);
      });

      await dao.cleanup();

      expect(await countOf(db.chapterTables), 1);
    });

    /// Seeds what a dirty restored file can hold: rows whose parent is gone.
    Future<void> addOrphans() async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      // Same number twice: an orphan is never counted as a duplicate too.
      await db
          .into(db.chapterTables)
          .insert(chapterRow('o1', mangaId: 'ghost'));
      await db
          .into(db.chapterTables)
          .insert(chapterRow('o2', mangaId: 'ghost'));
      await db.into(db.chapterTables).insert(chapterRow('n1', mangaId: null));
      await addImage('under-orphan', 'o1');
      await addImage('lost', 'ghost');
      await db.customStatement('PRAGMA foreign_keys = ON');
    }

    test('cleanup removes orphans', () async {
      await addOrphans();

      await dao.cleanup();

      expect(await countOf(db.chapterTables), 0);
      expect(await countOf(db.imageTables), 0);
    });

    test('a tag link to a missing manga does not stop the cleanup', () async {
      await addManga('m1');
      await addTag(1);
      await addTag(2);
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await link(2, 'ghost');
      await db.customStatement('PRAGMA foreign_keys = ON');

      await dao.cleanup();

      expect(await countOf(db.tagTables), 1);
      expect(await countOf(db.relationshipTables), 0);
    });

    test('cleanupSummary counts what cleanup deletes', () async {
      await addManga('m1');
      for (final id in ['a', 'b', 'c']) {
        await db.into(db.chapterTables).insert(chapterRow(id));
      }
      await addImage('kept', 'a');
      await addImage('copy', 'b');
      await addTag(1);
      await addTag(2);
      await addOrphans();
      final chapters = await countOf(db.chapterTables);
      final tags = await countOf(db.tagTables);

      final summary = await dao.cleanupSummary;
      expect(
        summary,
        const DiagnosticCleanupSummary(
          duplicateChapters: 2,
          duplicateTags: 1,
          orphanChapters: 3,
          orphanImages: 1,
        ),
      );

      await dao.cleanup();

      expect(
        chapters - await countOf(db.chapterTables),
        summary.duplicateChapters + summary.orphanChapters,
      );
      expect(tags - await countOf(db.tagTables), summary.duplicateTags);
      // `copy` and `under-orphan` go with their chapters and are not counted.
      expect(await countOf(db.imageTables), 1);
      expect((await dao.cleanupSummary).isEmpty, isTrue);
    });
  });
}
