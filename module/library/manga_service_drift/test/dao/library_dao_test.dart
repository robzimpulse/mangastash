import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';

void main() {
  late AppDatabase db;
  late LibraryDao libraryDao;
  late MangaDao mangaDao;
  late TagDao tagDao;

  final mangas = List.generate(
    10,
    (index) => MangaTablesCompanion(
      id: Value('manga_$index'),
      title: Value('title_$index'),
      coverUrl: Value('cover_url_$index'),
      status: Value('status_$index'),
      author: Value('author_$index'),
      description: Value('description_$index'),
      webUrl: Value('web_url_$index'),
      source: Value('source_$index'),
      createdAt: Value(DateTime.now()),
      updatedAt: Value(DateTime.now()),
    ),
  );

  final tags = List.generate(
    10,
    (index) => TagTablesCompanion(
      id: Value(index + 1),
      tagId: Value('tag_$index'),
      name: Value('name_$index'),
      source: const Value('source'),
      createdAt: Value(DateTime.now()),
      updatedAt: Value(DateTime.now()),
    ),
  );

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    libraryDao = LibraryDao(db);
    mangaDao = MangaDao(db);
    tagDao = TagDao(db);
  });

  tearDown(() => db.close());

  group('Library Dao Test', () {
    tearDown(() => db.clear());

    setUp(() async {
      await tagDao.adds(values: tags);

      for (final (index, manga) in mangas.indexed) {
        await mangaDao.adds(values: {manga: []});
        if (index.isEven) await libraryDao.add(manga.id.value);
      }
    });

    test('adding twice keeps one row', () async {
      final id = mangas.first.id.value;

      await libraryDao.add(id);

      final rows = await db.select(db.libraryTables).get();
      expect(rows.where((e) => e.mangaId == id), hasLength(1));
    });

    group('chapter check (#299)', () {
      setUp(() async {
        await libraryDao.remove('manga_6');
        await libraryDao.remove('manga_8');
        for (final (id, hour) in [
          ('manga_0', 10),
          ('manga_2', 8),
          ('manga_4', 12),
        ]) {
          await libraryDao.markChecked(
            mangaId: id,
            at: DateTime.utc(2026, 12, 25, hour),
          );
        }
      });

      test('due titles, longest ago first', () async {
        final due = await libraryDao.dueForCheck(
          before: DateTime.utc(2026, 12, 25, 10),
          now: DateTime.utc(2026, 12, 25, 12),
        );

        expect(due.map((e) => e.id), ['manga_2', 'manga_0']);
      });

      // The device clock was ahead during the check. Without this rule the
      // title waits until the real time passes that check.
      test('a title with a check time in the future is due', () async {
        final due = await libraryDao.dueForCheck(
          before: DateTime.utc(2026, 12, 25, 6),
          now: DateTime.utc(2026, 12, 25, 11),
        );

        expect(due.map((e) => e.id), ['manga_4']);
      });

      test('a title outside the library is not added', () async {
        final rows = await db.select(db.libraryTables).get();

        await libraryDao.markChecked(
          mangaId: 'manga_1',
          at: DateTime.utc(2026, 12, 25, 13),
        );

        expect(await db.select(db.libraryTables).get(), rows);
      });

      test('a check keeps the time when the title was added', () async {
        Future<DateTime> createdAt() async {
          final rows = await db.select(db.libraryTables).get();
          return rows.firstWhere((e) => e.mangaId == 'manga_0').createdAt;
        }

        final before = await createdAt();
        await libraryDao.markChecked(
          mangaId: 'manga_0',
          at: DateTime.utc(2027),
        );

        expect(await createdAt(), before);
      });
    });

    group('Get Library', () {
      test('With Non Empty Tags', () async {
        for (final manga in mangas) {
          await tagDao.detach(mangaId: manga.id.value);
          for (final tag in tags) {
            await tagDao.attach(mangaId: manga.id.value, tagId: tag.id.value);
          }
        }

        final result = await libraryDao.stream.first;
        expect(result.isNotEmpty, isTrue);
        
        final streams = await libraryDao.stream.first;
        expect(streams.isNotEmpty, isTrue);
      });

      test('With Empty Tags', () async {
        final result = await libraryDao.stream.first;
        expect(result.isNotEmpty, isTrue);
        
        // Test remove
        await libraryDao.remove(mangas.first.id.value);
        final afterRemove = await libraryDao.stream.first;
        expect(afterRemove.length, lessThan(result.length));
      });
    });
  });

  // Chapters per library title, for the Statistic page (#298).
  group('chapterCounts', () {
    late ChapterDao chapterDao;

    setUp(() async {
      chapterDao = ChapterDao(db);
      await mangaDao.adds(values: {mangas[0]: [], mangas[1]: []});
      await libraryDao.add('manga_0');
    });

    Future<void> addChapter(
      String id, {
      String mangaId = 'manga_0',
      String? number,
      String language = 'en',
      bool isRead = false,
    }) {
      return chapterDao.adds(
        values: {
          ChapterTablesCompanion(
            id: Value(id),
            mangaId: Value(mangaId),
            chapter: Value(number),
            translatedLanguage: Value(language),
            webUrl: Value('url_$id'),
            lastReadAt: Value(isRead ? DateTime(2026, 12, 23) : null),
          ): [],
        },
      );
    }

    test('counts a chapter number once over all languages', () async {
      await addChapter('1_en', number: '1', isRead: true);
      await addChapter('1_fr', number: '1', language: 'fr');
      await addChapter('2_en', number: '2');

      expect(await libraryDao.chapterCounts.first, const [
        ChapterCountModel(mangaId: 'manga_0', read: 1, total: 2),
      ]);
    });

    test('counts each chapter without a number on its own', () async {
      await addChapter('a', isRead: true);
      await addChapter('b');

      expect(await libraryDao.chapterCounts.first, const [
        ChapterCountModel(mangaId: 'manga_0', read: 1, total: 2),
      ]);
    });

    test('counts each chapter with a blank number on its own (#376)', () async {
      await addChapter('a', number: '', isRead: true);
      await addChapter('b', number: '');
      await addChapter('c', number: '  ');
      await addChapter('d', number: '1');

      expect(await libraryDao.chapterCounts.first, const [
        ChapterCountModel(mangaId: 'manga_0', read: 1, total: 4),
      ]);
    });

    test('keeps a title without chapters', () async {
      expect(await libraryDao.chapterCounts.first, const [
        ChapterCountModel(mangaId: 'manga_0', read: 0, total: 0),
      ]);
    });

    test('leaves out a title that is not in the library', () async {
      await addChapter('other', mangaId: 'manga_1', number: '1', isRead: true);

      expect(await libraryDao.chapterCounts.first, const [
        ChapterCountModel(mangaId: 'manga_0', read: 0, total: 0),
      ]);
    });

    test('updates when a chapter is read', () async {
      await addChapter('1', number: '1', isRead: true);
      await addChapter('2', number: '2');

      final counts = <List<ChapterCountModel>>[];
      final subscription = libraryDao.chapterCounts.listen(counts.add);
      await pumpEventQueue();
      await chapterDao.updateLastRead(
        chapterId: '2',
        at: DateTime(2026, 12, 24),
      );
      await pumpEventQueue();

      expect(counts.first.single.read, 1);
      expect(counts.last, const [
        ChapterCountModel(mangaId: 'manga_0', read: 2, total: 2),
      ]);
      await subscription.cancel();
    });
  });
}
