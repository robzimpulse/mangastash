// ChapterDao tests (#212): seeds chapters/images in an in-memory drift DB and
// verifies the atomic last-read update and image-removal operations, including
// cross-chapter isolation, never-backwards timestamps and concurrency.
// Usage: `fvm flutter test test/dao/chapter_dao_test.dart` from this module.
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';

void main() {
  late AppDatabase db;
  late ChapterDao dao;
  late ImageDao imageDao;

  setUp(() async {
    db = AppDatabase(executor: MemoryExecutor());
    dao = ChapterDao(db);
    imageDao = ImageDao(db);

    // v3 FK: the chapter fixtures reference these manga ids.
    await db.mangaDao.adds(values: {
      const MangaTablesCompanion(
        id: Value('manga_id_1'),
        title: Value('manga_id_1'),
      ): const [],
      const MangaTablesCompanion(
        id: Value('manga_id_new'),
        title: Value('manga_id_new'),
      ): const [],
    });
  });

  final chapters = List.generate(
    10,
    (chpIdx) => (
      ChapterTablesCompanion(
        id: Value('id_$chpIdx'),
        title: Value('title_$chpIdx'),
        mangaId: const Value('manga_id_1'),
        volume: Value('volume_$chpIdx'),
        chapter: Value('chapter_$chpIdx'),
        translatedLanguage: Value('translated_language_$chpIdx'),
        scanlationGroup: Value('scanlation_group_$chpIdx'),
        webUrl: Value('web_url_$chpIdx'),
        lastReadAt: Value(DateTime.timestamp()),
      ),
      List.generate(10, (imgIdx) => 'chapter_id_${chpIdx}_image_url_$imgIdx'),
    ),
  );

  tearDown(() => db.close());

  test('Create Delete Chapters', () async {
    final results = await dao.adds(
      values: {for (final chapter in chapters) chapter.$1: chapter.$2},
    );
    expect((await dao.all).length, equals(results.length));
    expect((await imageDao.all).length, equals((results.length) * 10));

    await dao.remove(ids: results.map((e) => e.chapter?.id).nonNulls.toList());
    expect((await dao.all).length, equals(0));
    expect((await imageDao.all).length, equals(0));
  });

  group('Cascade Images on Remove (#102)', () {
    setUp(() async {
      await dao.adds(
        values: {for (final (chapter, images) in chapters) chapter: images},
      );
    });

    tearDown(() => db.clear());

    test('remove by mangaIds deletes the manga chapters images', () async {
      await dao.remove(mangaIds: ['manga_id_1']);

      expect((await dao.all).length, equals(0));
      expect((await imageDao.all).length, equals(0));
    });

    test('remove by webUrls deletes the chapters images', () async {
      await dao.remove(webUrls: ['web_url_0']);

      expect((await dao.all).length, equals(chapters.length - 1));
      expect((await imageDao.all).length, equals((chapters.length - 1) * 10));
    });
  });

  group('Chapter Dao Test', () {
    setUp(() async {
      await dao.adds(
        values: {for (final (chapter, images) in chapters) chapter: images},
      );
    });

    tearDown(() async => await db.clear());

    group('Specific Cases', () {
      test('Update Last Read At', () async {
        final chapter = (
          const ChapterTablesCompanion(
            id: Value('id_new'),
            title: Value('title_new'),
            mangaId: Value('manga_id_new'),
            volume: Value('volume_new'),
            chapter: Value('chapter_new'),
            translatedLanguage: Value('translated_language_new'),
            scanlationGroup: Value('scanlation_group_new'),
            webUrl: Value('web_url_new'),
          ),
          List.generate(10, (imgIdx) => 'chapter_id_new_image_url_$imgIdx'),
        );

        final chapterUpdated = (
          chapter.$1.copyWith(lastReadAt: Value(DateTime.timestamp())),
          chapter.$2,
        );

        await dao.adds(values: {chapter.$1: chapter.$2});
        expect((await dao.all).length, equals(chapters.length + 1));

        final a = await dao.search(ids: [chapter.$1.id.value]);
        expect(a.first.chapter?.lastReadAt == null, isTrue);

        await dao.adds(values: {chapterUpdated.$1: chapterUpdated.$2});
        expect((await dao.all).length, equals(chapters.length + 1));

        final b = await dao.search(ids: [chapter.$1.id.value]);
        expect(b.first.chapter?.lastReadAt == null, isFalse);

        await dao.adds(values: {chapter.$1: chapter.$2});
        expect((await dao.all).length, equals(chapters.length + 1));

        final c = await dao.search(ids: [chapter.$1.id.value]);
        expect(c.first.chapter?.lastReadAt == null, isFalse);
      });

      test('Re-sync with absent mangaId preserves existing mangaId (#101)', () async {
        const reSync = ChapterTablesCompanion(
          id: Value('id_0'),
          title: Value('title_0_updated'),
          webUrl: Value('web_url_0'),
        );

        await dao.adds(values: {reSync: const []});

        final stored = await dao.search(ids: ['id_0']);
        expect(stored.single.chapter?.mangaId, equals('manga_id_1'));
        expect(stored.single.chapter?.title, equals('title_0_updated'));

        final byManga = await dao.search(mangaIds: ['manga_id_1']);
        expect(byManga.length, equals(chapters.length));
        expect(byManga.map((e) => e.chapter?.id), contains('id_0'));
      });

      test('Upserting an existing chapter keeps its images (#137)', () async {
        final (chapter, images) = chapters.first;

        // A changed field + const [] image list — the REPLACE path used to
        // wipe the chapter row and cascade its images away.
        final updated = chapter.copyWith(
          title: Value('${chapter.title.value}_updated'),
        );
        await dao.adds(values: {updated: const []});

        final stored = await dao.search(ids: [chapter.id.value]);
        expect(stored.single.chapter?.title, equals('title_0_updated'));

        final storedImages = await imageDao.search(
          chapterIds: [chapter.id.value],
        );
        expect(storedImages, hasLength(images.length));
      });

      test('Distinct chapters may share a title (#218)', () async {
        // v8 dropped the title-bearing unique keys: two chapters of the
        // same manga with identical titles but distinct ids/webUrls (the
        // same number republished by another scanlation group) both
        // persist, and the first keeps its images. Under the v7 keys the
        // second insert collided on {mangaId, title} and overwrote the
        // first row.
        const first = ChapterTablesCompanion(
          id: Value('dup_id_1'),
          title: Value('Extra'),
          mangaId: Value('manga_id_1'),
          webUrl: Value('dup_web_url_1'),
        );
        const second = ChapterTablesCompanion(
          id: Value('dup_id_2'),
          title: Value('Extra'),
          mangaId: Value('manga_id_1'),
          webUrl: Value('dup_web_url_2'),
        );

        await dao.adds(values: {first: const ['dup_image_url_1']});
        await dao.adds(values: {second: const []});

        final stored = await dao.search(titles: ['Extra']);
        expect(stored, hasLength(2));
        expect(
          stored.map((e) => e.chapter?.webUrl).toSet(),
          equals({'dup_web_url_1', 'dup_web_url_2'}),
        );

        final kept = await dao.search(ids: [first.id.value]);
        expect(kept.single.chapter?.webUrl, equals('dup_web_url_1'));
        expect(
          kept.single.images.map((e) => e.webUrl),
          equals(['dup_image_url_1']),
        );
      });
    });

    group('With New Value', () {
      final chapter = (
        ChapterTablesCompanion(
          id: const Value('id_new'),
          title: const Value('title_new'),
          mangaId: const Value('manga_id_new'),
          volume: const Value('volume_new'),
          chapter: const Value('chapter_new'),
          translatedLanguage: const Value('translated_language_new'),
          scanlationGroup: const Value('scanlation_group_new'),
          webUrl: const Value('web_url_new'),
          lastReadAt: Value(DateTime.timestamp()),
        ),
        List.generate(10, (imgIdx) => 'chapter_id_new_image_url_$imgIdx'),
      );

      test('Add Value', () async {
        await dao.adds(values: {chapter.$1: chapter.$2});
        expect((await dao.all).length, equals(chapters.length + 1));
        expect((await imageDao.all).length, equals((chapters.length + 1) * 10));
      });

      group('Search Value', () {
        test('By Id', () async {
          expect(
            (await dao.search(ids: [chapter.$1.id.value])).length,
            equals(0),
          );
        });
        test('By Manga Id', () async {
          final result = await dao.search(
            mangaIds: [chapter.$1.mangaId.value!],
          );
          expect(result.length, equals(0));
        });
        test('By Title', () async {
          expect(
            (await dao.search(titles: [chapter.$1.title.value!])).length,
            equals(0),
          );
        });
        test('By Volume', () async {
          expect(
            (await dao.search(volumes: [chapter.$1.volume.value!])).length,
            equals(0),
          );
        });
        test('By Chapter', () async {
          expect(
            (await dao.search(chapters: [chapter.$1.chapter.value!])).length,
            equals(0),
          );
        });
        test('By Translated Language', () async {
          final result = await dao.search(
            translatedLanguages: [chapter.$1.translatedLanguage.value!],
          );
          expect(result.length, equals(0));
        });
        test('By Scanlation Group', () async {
          final result = await dao.search(
            scanlationGroups: [chapter.$1.scanlationGroup.value!],
          );
          expect(result.length, equals(0));
        });
        test('By Web Url', () async {
          expect(
            (await dao.search(webUrls: [chapter.$1.webUrl.value!])).length,
            equals(0),
          );
        });
      });
    });

    group('With Old Value', () {
      final chapter = ([...chapters]..shuffle()).first;

      test('Add Value', () async {
        await dao.adds(values: {chapter.$1: chapter.$2});
        expect((await dao.all).length, equals(chapters.length));
        expect((await imageDao.all).length, equals((chapters.length) * 10));
      });

      group('Search Value', () {
        test('By Id', () async {
          expect(
            (await dao.search(ids: [chapter.$1.id.value])).length,
            equals(1),
          );
        });
        test('By Manga Id', () async {
          final result = await dao.search(
            mangaIds: [chapter.$1.mangaId.value!],
          );
          expect(result.length, equals(chapters.length));
        });
        test('By Title', () async {
          expect(
            (await dao.search(titles: [chapter.$1.title.value!])).length,
            equals(1),
          );
        });
        test('By Volume', () async {
          expect(
            (await dao.search(volumes: [chapter.$1.volume.value!])).length,
            equals(1),
          );
        });
        test('By Chapter', () async {
          expect(
            (await dao.search(chapters: [chapter.$1.chapter.value!])).length,
            equals(1),
          );
        });
        test('By Translated Language', () async {
          final result = await dao.search(
            translatedLanguages: [chapter.$1.translatedLanguage.value!],
          );
          expect(result.length, equals(1));
        });
        test('By Scanlation Group', () async {
          final result = await dao.search(
            scanlationGroups: [chapter.$1.scanlationGroup.value!],
          );
          expect(result.length, equals(1));
        });
        test('By Web Url', () async {
          expect(
            (await dao.search(webUrls: [chapter.$1.webUrl.value!])).length,
            equals(1),
          );
        });
      });
    });

    group('More Methods', () {
      test('getNeighbourChapters', () async {
        final current = chapters.first;
        final next = await dao.getNeighbourChapters(
          chapterId: current.$1.id.value,
          count: 1,
          direction: NextChapterDirection.next,
        );
        final prev = await dao.getNeighbourChapters(
          chapterId: current.$1.id.value,
          count: 1,
          direction: NextChapterDirection.previous,
        );
        expect(next, isNotNull);
        expect(prev, isNotNull);
      });

      test('listenDownloadedChapterId', () async {
        final firstMangaId = chapters.first.$1.mangaId.value!;
        final stream = dao.listenDownloadedChapterId(mangaId: firstMangaId);
        final result = await stream.first;
        expect(result, isNotNull);
      });
    });
  });

  group('Atomic updates (#212)', () {
    // Drift stores DateTime as milliseconds; compare at second precision.
    DateTime seconds(DateTime value) => DateTime.fromMillisecondsSinceEpoch(
      (value.millisecondsSinceEpoch ~/ 1000) * 1000,
    );

    setUp(() async {
      await dao.adds(
        values: {for (final (chapter, images) in chapters) chapter: images},
      );
    });

    tearDown(() async => await db.clear());

    test('updateLastRead sets a null lastReadAt', () async {
      const nullRead = (
        ChapterTablesCompanion(
          id: Value('id_null_read'),
          title: Value('title_null_read'),
          mangaId: Value('manga_id_new'),
          webUrl: Value('web_url_null_read'),
        ),
        ['null_read_image_0'],
      );
      await dao.adds(values: {nullRead.$1: nullRead.$2});

      final at = DateTime.now();
      await dao.updateLastRead(chapterId: 'id_null_read', at: at);

      final stored = await dao.search(ids: ['id_null_read']);
      expect(stored.single.chapter?.lastReadAt, isNotNull);
      expect(seconds(stored.single.chapter!.lastReadAt!), equals(seconds(at)));
    });

    test('updateLastRead ignores an older time', () async {
      final original = chapters.first.$1.lastReadAt.value!;
      await dao.updateLastRead(
        chapterId: 'id_0',
        at: original.subtract(const Duration(days: 1)),
      );

      final stored = await dao.search(ids: ['id_0']);
      expect(seconds(stored.single.chapter!.lastReadAt!), equals(seconds(original)));
    });

    test('updateLastRead leaves images untouched', () async {
      List<(String, int, String)> snapshot(List<ImageDrift> images) =>
          images.map((e) => (e.id, e.order, e.webUrl)).toList();

      final before = snapshot(await imageDao.search(chapterIds: ['id_0']));
      await dao.updateLastRead(chapterId: 'id_0', at: DateTime.now());
      final after = snapshot(await imageDao.search(chapterIds: ['id_0']));

      expect(after, equals(before));
    });

    test('removeImages deletes only the given urls of the given chapter',
        () async {
      final id0Images = chapters.first.$2;
      final id1Images = chapters[1].$2;
      await imageDao.adds('id_0', values: [...id0Images, 'shared_url']);
      await imageDao.adds('id_1', values: [...id1Images, 'shared_url']);

      expect(await imageDao.search(chapterIds: ['id_0']), hasLength(11));

      await dao.removeImages(
        chapterId: 'id_0',
        webUrls: ['chapter_id_0_image_url_3', 'shared_url'],
      );

      final remaining = await imageDao.search(chapterIds: ['id_0']);
      expect(remaining, hasLength(9));
      expect(
        remaining.map((e) => e.webUrl),
        equals(id0Images.where((e) => e != 'chapter_id_0_image_url_3')),
      );

      final other = await imageDao.search(chapterIds: ['id_1']);
      expect(other.map((e) => e.webUrl), contains('shared_url'));
    });

    test('removeImages with empty urls is a no-op', () async {
      final before = await imageDao.all;
      await dao.removeImages(chapterId: 'id_0', webUrls: const []);
      expect(await imageDao.all, equals(before));
    });

    test('unknown chapter id is a no-op', () async {
      await expectLater(
        dao.updateLastRead(chapterId: 'missing', at: DateTime.now()),
        completes,
      );
      await expectLater(
        dao.removeImages(chapterId: 'missing', webUrls: ['anything']),
        completes,
      );
      expect((await dao.all).length, equals(chapters.length));
      expect((await imageDao.all).length, equals(chapters.length * 10));
    });

    test('concurrent updates keep every change', () async {
      final at = DateTime.now().add(const Duration(days: 1));
      await Future.wait([
        dao.removeImages(
          chapterId: 'id_0',
          webUrls: ['chapter_id_0_image_url_1'],
        ),
        dao.removeImages(
          chapterId: 'id_0',
          webUrls: ['chapter_id_0_image_url_2'],
        ),
        dao.updateLastRead(chapterId: 'id_0', at: at),
      ]);

      final remaining = await imageDao.search(chapterIds: ['id_0']);
      expect(remaining, hasLength(8));
      final urls = remaining.map((e) => e.webUrl).toList();
      expect(urls, isNot(contains('chapter_id_0_image_url_1')));
      expect(urls, isNot(contains('chapter_id_0_image_url_2')));

      final stored = await dao.search(ids: ['id_0']);
      expect(seconds(stored.single.chapter!.lastReadAt!), equals(seconds(at)));
    });
  });

  group('Batched adds (#245)', () {
    // Drift stores DateTime at second precision.
    DateTime seconds(DateTime value) => DateTime.fromMillisecondsSinceEpoch(
      (value.millisecondsSinceEpoch ~/ 1000) * 1000,
    );

    tearDown(() async => await db.clear());

    test('returns empty list for empty input (#245)', () async {
      expect(await dao.adds(values: const {}), isEmpty);
    });

    test(
      'merges duplicate keys within a single adds call sequentially (#245)',
      () async {
        const first = ChapterTablesCompanion(
          id: Value('dup_batch_id'),
          title: Value('First'),
          mangaId: Value('manga_id_1'),
          webUrl: Value('dup_batch_url'),
        );
        const second = ChapterTablesCompanion(
          title: Value('Second'),
          chapter: Value('2'),
          webUrl: Value('dup_batch_url'),
        );

        final results = await dao.adds(
          values: {first: const [], second: const []},
        );

        expect(results, hasLength(2));
        final stored = await dao.search(webUrls: ['dup_batch_url']);
        expect(stored, hasLength(1));
        expect(stored.single.chapter?.id, equals('dup_batch_id'));
        expect(stored.single.chapter?.mangaId, equals('manga_id_1'));
        expect(stored.single.chapter?.title, equals('Second'));
        expect(stored.single.chapter?.chapter, equals('2'));
      },
    );

    test(
      'seeds and re-syncs 3,000 chapters preserving merge rules and images (#245)',
      () async {
        final t1 = seconds(DateTime.utc(2026, 6, 1, 12));
        final t2 = seconds(DateTime.utc(2026, 6, 2, 12));
        const count = 3000;

        final coldInput = <ChapterTablesCompanion, List<String>>{
          for (var i = 0; i < count; i++)
            ChapterTablesCompanion(
              title: Value('Ch $i'),
              mangaId: const Value('manga_id_1'),
              chapter: Value('$i'),
              webUrl: Value('https://example.com/ch/$i'),
              lastReadAt: i == 0 ? Value(t1) : const Value.absent(),
            ): i < 5 ? ['https://img/$i/1.jpg'] : const [],
        };

        final coldResults = await dao.adds(values: coldInput);
        expect(coldResults, hasLength(count));
        expect((await dao.all).length, equals(count));
        expect((await imageDao.all).length, equals(5));
        for (var i = 0; i < count; i++) {
          expect(
            coldResults[i].chapter?.webUrl,
            equals('https://example.com/ch/$i'),
          );
        }

        final ch0Id = coldResults[0].chapter!.id;
        final ch1Id = coldResults[1].chapter!.id;

        final warmInput = <ChapterTablesCompanion, List<String>>{
          // i == 0: match by id, older lastReadAt ignored, title updated, empty images kept.
          ChapterTablesCompanion(
            id: Value(ch0Id),
            title: const Value('Ch 0 Updated'),
            mangaId: const Value('manga_id_1'),
            chapter: const Value('0'),
            webUrl: const Value('https://example.com/ch/0'),
            lastReadAt: Value(t1.subtract(const Duration(days: 1))),
          ): const [],
          // i == 1: match by webUrl (absent id & mangaId), newer lastReadAt applied, empty images kept.
          ChapterTablesCompanion(
            title: const Value('Ch 1'),
            chapter: const Value('1'),
            webUrl: const Value('https://example.com/ch/1'),
            lastReadAt: Value(t2),
          ): const [],
          // i >= 2: unchanged fields -> skipped cleanly, stored images for i == 2..4 kept.
          for (var i = 2; i < count; i++)
            ChapterTablesCompanion(
              title: Value('Ch $i'),
              mangaId: const Value('manga_id_1'),
              chapter: Value('$i'),
              webUrl: Value('https://example.com/ch/$i'),
            ): const [],
        };

        final warmResults = await dao.adds(values: warmInput);
        expect(warmResults, hasLength(count));
        expect((await dao.all).length, equals(count));
        expect((await imageDao.all).length, equals(5));

        final ch0 = (await dao.search(ids: [ch0Id])).single;
        expect(ch0.chapter?.title, equals('Ch 0 Updated'));
        expect(seconds(ch0.chapter!.lastReadAt!), equals(t1));
        expect(
          ch0.images.map((e) => e.webUrl),
          equals(['https://img/0/1.jpg']),
        );

        final ch1 = (await dao.search(ids: [ch1Id])).single;
        expect(ch1.chapter?.id, equals(ch1Id));
        expect(ch1.chapter?.mangaId, equals('manga_id_1'));
        expect(seconds(ch1.chapter!.lastReadAt!), equals(t2));
        expect(
          ch1.images.map((e) => e.webUrl),
          equals(['https://img/1/1.jpg']),
        );

        for (var i = 2; i < 5; i++) {
          final stored =
              (await dao.search(webUrls: ['https://example.com/ch/$i'])).single;
          expect(
            stored.images.map((e) => e.webUrl),
            equals(['https://img/$i/1.jpg']),
          );
        }
      },
    );

    test(
      'evicts stale map keys and preserves slots on id or webUrl rename in one adds call (#245)',
      () async {
        // Case A: a known webUrl keeps the first id (#262)
        const a1 = ChapterTablesCompanion(
          id: Value('ren_id_1'),
          webUrl: Value('ren_u1'),
          mangaId: Value('manga_id_1'),
          title: Value('A'),
        );
        const a2 = ChapterTablesCompanion(
          id: Value('ren_id_2'),
          webUrl: Value('ren_u1'),
          title: Value('B'),
        );

        final renResults = await dao.adds(
          values: {
            a1: const ['https://img/ren1.jpg'],
            a2: const [],
          },
        );

        expect(renResults, hasLength(2));
        expect(renResults[0].chapter?.id, equals('ren_id_1'));
        expect(renResults[1].chapter?.id, equals('ren_id_1'));
        final renStored = await dao.search(webUrls: ['ren_u1']);
        expect(renStored, hasLength(1));
        expect(renStored.single.chapter?.id, equals('ren_id_1'));
        expect(renStored.single.chapter?.title, equals('B'));
        final renImages = await imageDao.search(chapterIds: ['ren_id_1']);
        expect(
          renImages.map((e) => e.webUrl),
          equals(['https://img/ren1.jpg']),
        );

        // Case B: stale webUrl eviction
        await dao.adds(
          values: {
            const ChapterTablesCompanion(
              id: Value('url_id_1'),
              webUrl: Value('old_u'),
              mangaId: Value('manga_id_1'),
              title: Value('Old'),
            ): const [],
          },
        );

        await dao.adds(
          values: {
            const ChapterTablesCompanion(
              id: Value('url_id_1'),
              webUrl: Value('new_u'),
              title: Value('New'),
            ): const [],
            const ChapterTablesCompanion(
              id: Value('url_id_2'),
              webUrl: Value('old_u'),
              mangaId: Value('manga_id_1'),
              title: Value('ReusedOldUrl'),
            ): const [],
          },
        );

        final u1 = (await dao.search(ids: ['url_id_1'])).single;
        final u2 = (await dao.search(ids: ['url_id_2'])).single;
        expect(u1.chapter?.webUrl, equals('new_u'));
        expect(u2.chapter?.webUrl, equals('old_u'));
      },
    );

    test(
      'skipped duplicate in the same adds call returns DB-rounded DateTime (#245)',
      () async {
        final subSecond = DateTime.utc(2026, 6, 1, 12, 0, 0, 500);
        final first = ChapterTablesCompanion(
          id: const Value('dup_dt_1'),
          webUrl: const Value('dup_dt_u'),
          mangaId: const Value('manga_id_1'),
          title: const Value('Same'),
          lastReadAt: Value(subSecond),
        );
        final second = ChapterTablesCompanion(
          webUrl: const Value('dup_dt_u'),
          title: const Value('Same'),
          lastReadAt: Value(subSecond),
        );

        final results = await dao.adds(
          values: {first: const [], second: const []},
        );

        expect(results, hasLength(2));
        expect(results[1].chapter, equals(results[0].chapter));
      },
    );
  });

  // Issue #262: a web address that is already stored decides the row id, so
  // an incoming row with another id must not rename the row or fail.
  group('Known web address (#262)', () {
    const stored = ChapterTablesCompanion(
      id: Value('c1'),
      title: Value('Old'),
      mangaId: Value('manga_id_1'),
      webUrl: Value('known_url'),
    );

    test('a known web address keeps its id', () async {
      await dao.adds(values: {stored: const ['img_1', 'img_2']});

      final results = await dao.adds(
        values: {
          const ChapterTablesCompanion(
            id: Value('c2'),
            title: Value('New'),
            webUrl: Value('known_url'),
          ): const [],
        },
      );

      expect(results.single.chapter?.id, 'c1');
      final row = (await dao.all).single;
      expect(row.chapter?.id, 'c1');
      expect(row.chapter?.title, 'New');
      expect(row.images.map((e) => e.webUrl), ['img_1', 'img_2']);
    });

    test('an unchanged row with a new id is not written', () async {
      final before = DateTime.utc(2026, 1, 1);
      await dao.adds(
        values: {stored.copyWith(updatedAt: Value(before)): const []},
      );

      final results = await dao.adds(
        values: {
          stored.copyWith(
            id: const Value('c2'),
            updatedAt: Value(DateTime.utc(2026, 2, 1)),
          ): const [],
        },
      );

      expect(results.single.chapter?.id, 'c1');
      final row = (await dao.all).single;
      expect(row.chapter?.updatedAt.toUtc(), before);
    });

    test('the id wins and an address of another row stays there', () async {
      await dao.adds(
        values: {
          stored: const [],
          stored.copyWith(
            id: const Value('c2'),
            webUrl: const Value('other_url'),
          ): const [],
        },
      );

      final results = await dao.adds(
        values: {
          stored.copyWith(
            title: const Value('New'),
            webUrl: const Value('other_url'),
          ): const [],
        },
      );

      expect(results.single.chapter?.id, 'c1');
      expect(
        (await dao.all).map(
          (e) => (e.chapter?.id, e.chapter?.title, e.chapter?.webUrl),
        ),
        unorderedEquals([
          ('c1', 'New', 'known_url'),
          ('c2', 'Old', 'other_url'),
        ]),
      );
    });

    test('ids that move between known addresses do not fail', () async {
      final other = stored.copyWith(
        id: const Value('c2'),
        webUrl: const Value('other_url'),
      );
      await dao.adds(values: {stored: const [], other: const []});

      await dao.adds(
        values: {
          stored.copyWith(id: const Value('c3')): const [],
          other.copyWith(id: const Value('c1')): const [],
        },
      );

      expect(
        (await dao.all).map((e) => (e.chapter?.id, e.chapter?.webUrl)),
        unorderedEquals([('c1', 'known_url'), ('c2', 'other_url')]),
      );
    });
  });

  // Issue #323: next and previous stay in the language of the open chapter,
  // give one chapter for each number and prefer the group of that chapter.
  group('Neighbour chapters (#323)', () {
    Future<void> seed(
      List<(String, String?, String?, String?)> rows, {
      String mangaId = 'manga_id_1',
    }) async {
      await dao.adds(
        values: {
          for (final (id, number, language, group) in rows)
            ChapterTablesCompanion(
              id: Value(id),
              mangaId: Value(mangaId),
              chapter: Value(number),
              translatedLanguage: Value(language),
              scanlationGroup: Value(group),
            ): ['${id}_img_0', '${id}_img_1'],
        },
      );
    }

    Future<List<String?>> neighbours(
      String chapterId,
      NextChapterDirection direction,
      int count,
    ) async {
      final result = await dao.getNeighbourChapters(
        chapterId: chapterId,
        count: count,
        direction: direction,
      );
      for (final model in result) {
        final id = model.chapter?.id;
        expect(
          model.images.map((e) => e.webUrl),
          ['${id}_img_0', '${id}_img_1'],
        );
      }
      return [...result.map((e) => e.chapter?.id)];
    }

    setUp(
      () => seed(const [
        ('en1', '1', 'en', 'A'),
        ('fr1.5', '1.5', 'fr', 'A'),
        ('en2a', '2', 'en', 'B'),
        ('en2b', '2', 'en', 'A'),
        ('en2c', '2', 'en', null),
        ('en10', '10', 'en', 'A'),
        ('en10.5', '10.5', 'en', 'B'),
        ('fr11', '11', 'fr', 'A'),
        ('n1', '1', null, null),
        ('n2', '2', null, null),
        ('x', null, 'en', 'A'),
      ]),
    );

    const next = NextChapterDirection.next;
    const previous = NextChapterDirection.previous;

    for (final (open, direction, count, expected) in const [
      ('en1', next, 1, ['en2b']),
      ('en1', next, 3, ['en2b', 'en10', 'en10.5']),
      ('en1', next, 0, <String>[]),
      ('en10.5', next, 1, <String>[]),
      ('n1', next, 5, ['n2']),
      ('en10.5', previous, 2, ['en10', 'en2a']),
      ('en10', previous, 2, ['en2b', 'en1']),
      ('n2', previous, 1, ['n1']),
    ]) {
      test('${direction.name} $count of $open is $expected', () async {
        expect(await neighbours(open, direction, count), expected);
      });
    }

    test('a chapter without a number counts as 0', () async {
      expect(await neighbours('x', next, 1), ['en1']);
      expect(await neighbours('x', previous, 1), isEmpty);
    });

    test('the lowest id is used when the group lacks a number', () async {
      await seed(const [('en1c', '1', 'en', 'C')]);

      expect(await neighbours('en1c', next, 1), ['en2a']);
    });

    test('a chapter without a group stays without a group', () async {
      await seed(const [('en1n', '1', 'en', null)]);

      expect(await neighbours('en1n', next, 1), ['en2c']);
    });

    test('a version suffix keeps the number of its chapter', () async {
      await seed(
        const [
          ('v9', '9', 'en', 'A'),
          ('v10', '10', 'en', 'A'),
          ('v10v2', '10v2', 'en', 'A'),
          ('v11', '11', 'en', 'A'),
        ],
        mangaId: 'manga_id_new',
      );

      expect(await neighbours('v10v2', next, 1), ['v11']);
      expect(await neighbours('v10v2', previous, 1), ['v9']);
    });

    test('chapters without a number are never neighbours (#362)', () async {
      await seed(
        const [
          ('p0', '0', 'en', 'A'),
          ('p0.5', '0.5', 'en', 'A'),
          ('p1', '1', 'en', 'A'),
          ('p7', ' 7', 'en', 'A'),
          ('e1', '', 'en', 'A'),
          ('e2', 'Prologue', 'en', 'A'),
          ('e3', 'Vol 3', 'en', 'A'),
        ],
        mangaId: 'manga_id_new',
      );

      expect(await neighbours('p1', previous, 5), ['p0.5', 'p0']);
      expect(await neighbours('p1', next, 5), ['p7']);
      expect(await neighbours('e2', next, 1), ['p0.5']);
    });

    test('a missing chapter has no neighbours (#362)', () async {
      expect(await neighbours('gone', next, 1), isEmpty);
    });
  });

  group('Downloaded chapters (#321)', () {
    Future<void> store(String webUrl) => db
        .into(db.fileTables)
        .insert(FileTablesCompanion.insert(webUrl: webUrl, relativePath: '$webUrl.png'));

    setUp(() async {
      await dao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-1'),
          mangaId: Value('manga_id_1'),
          chapter: Value('1'),
        ): ['u1', 'u2'],
      });
    });

    test('isDownloaded is false for a chapter without pages', () async {
      await dao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-0'),
          mangaId: Value('manga_id_1'),
          chapter: Value('0'),
        ): [],
      });

      expect(await dao.isDownloaded(chapterId: 'c-0'), isFalse);
    });

    test('isDownloaded needs every page', () async {
      expect(await dao.isDownloaded(chapterId: 'c-1'), isFalse);

      await store('u1');
      expect(await dao.isDownloaded(chapterId: 'c-1'), isFalse);

      await store('u2');
      expect(await dao.isDownloaded(chapterId: 'c-1'), isTrue);
    });

    test('hasStoredPage needs one page of the chapter', () async {
      await store('other');
      expect(await dao.hasStoredPage(chapterId: 'c-1'), isFalse);

      await store('u1');
      await store('u2');
      expect(await dao.hasStoredPage(chapterId: 'c-1'), isTrue);
    });

    test('a repeated page address counts for both pages', () async {
      await dao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-2'),
          mangaId: Value('manga_id_1'),
          chapter: Value('2'),
        ): ['same', 'same'],
      });

      expect(await dao.isDownloaded(chapterId: 'c-2'), isFalse);
      await store('same');
      expect(await dao.isDownloaded(chapterId: 'c-2'), isTrue);
    });

    test('downloadedMangaIds holds titles with one complete chapter (#329)', () async {
      await db.mangaDao.adds(values: {
        const MangaTablesCompanion(
          id: Value('manga_id_3'),
          title: Value('manga_id_3'),
        ): const [],
      });
      await dao.adds(values: {
        const ChapterTablesCompanion(
          id: Value('c-1b'),
          mangaId: Value('manga_id_1'),
          chapter: Value('1.5'),
        ): ['v1'],
        const ChapterTablesCompanion(
          id: Value('c-2'),
          mangaId: Value('manga_id_new'),
          chapter: Value('2'),
        ): ['w1', 'w2'],
        const ChapterTablesCompanion(
          id: Value('c-3'),
          mangaId: Value('manga_id_3'),
          chapter: Value('3'),
        ): [],
      });
      for (final url in ['u1', 'u2', 'w1']) {
        await store(url);
      }
      final ids = <Set<String>>[];
      final subscription = dao.downloadedMangaIds.listen(ids.add);
      addTearDown(() => subscription.cancel());
      await pumpEventQueue();
      expect(ids.last, {'manga_id_1'});

      await store('w2');
      await pumpEventQueue();
      expect(ids.last, {'manga_id_1', 'manga_id_new'});
    });

    test('listenDownloadedChapterId reports a chapter after its last page is stored', () async {
      final ids = <List<String>>[];
      final subscription = dao
          .listenDownloadedChapterId(mangaId: 'manga_id_1')
          .listen((rows) => ids.add(rows.map((e) => e.id).toList()));
      addTearDown(() => subscription.cancel());
      await pumpEventQueue();

      await store('u1');
      await pumpEventQueue();
      expect(ids.last, isEmpty);

      await store('u2');
      await pumpEventQueue();
      expect(ids.last, ['c-1']);

      await (db.delete(db.fileTables)..where((f) => f.webUrl.equals('u2'))).go();
      await pumpEventQueue();
      expect(ids.last, isEmpty);
    });
  });
}
