import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockPathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String path;
  MockPathProviderPlatform(this.path);

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late MangaDao dao;
  late TagDao tagDao;
  late ChapterDao chapterDao;
  late ImageDao imageDao;
  late LibraryDao libraryDao;
  late FileDao fileDao;
  late Directory supportDir;

  final mangas = List.generate(
    10,
    (mangaIdx) => (
      MangaTablesCompanion(
        id: Value('manga_$mangaIdx'),
        title: Value('title_$mangaIdx'),
        coverUrl: Value('cover_url_$mangaIdx'),
        status: Value('status_$mangaIdx'),
        author: Value('value_$mangaIdx'),
        description: Value('description_$mangaIdx'),
        webUrl: Value('web_url_$mangaIdx'),
        source: Value('source_$mangaIdx'),
      ),
      List.generate(10, (index) => 'name_$index'),
    ),
  );

  setUp(() async {
    supportDir = await const LocalFileSystem().systemTempDirectory
        .createTemp('manga_dao_test');
    PathProviderPlatform.instance = MockPathProviderPlatform(supportDir.path);
    db = AppDatabase(executor: MemoryExecutor());
    dao = MangaDao(db);
    tagDao = TagDao(db);
    chapterDao = ChapterDao(db);
    imageDao = ImageDao(db);
    libraryDao = LibraryDao(db);
    fileDao = FileDao(db);
    await (await db.databaseDirectory()).create(recursive: true);
  });

  tearDown(() => db.close());

  test('Create Delete Mangas', () async {
    final results = await dao.adds(
      values: {for (final (manga, tags) in mangas) manga: tags},
    );
    expect((await dao.all).length, equals(results.length));

    await dao.remove(ids: results.map((e) => e.manga?.id).nonNulls.toList());
    expect((await dao.all).length, equals(0));
  });

  // Issue #131: artist is a persisted column — adds() must keep it and
  // search() must return it.
  test('Create keeps artist (#131)', () async {
    final (manga, tags) = mangas.first;
    final withArtist = manga.copyWith(artist: const Value('artist_0'));

    await dao.adds(values: {withArtist: tags});

    final result = await dao.search(ids: [manga.id.value]);
    expect(result.single.manga?.artist, 'artist_0');
  });

  test('Remove cascades children (#102)', () async {
    final (manga, tags) = mangas.first;
    const otherMangaId = 'manga_other';

    await dao.adds(values: {manga: tags});
    await dao.adds(values: {
      mangas[1].$1.copyWith(id: const Value(otherMangaId)): [],
    });

    final chapter = ChapterTablesCompanion(
      id: const Value('chapter_1'),
      mangaId: Value(manga.id.value),
      title: const Value('chapter_title'),
      webUrl: const Value('chapter_web_url'),
    );

    final otherChapter = ChapterTablesCompanion(
      id: const Value('chapter_other'),
      mangaId: const Value(otherMangaId),
      title: const Value('chapter_title_other'),
      webUrl: const Value('chapter_web_url_other'),
    );

    await chapterDao.adds(values: {chapter: ['image_url_a', 'image_url_b']});
    await chapterDao.adds(values: {otherChapter: ['image_url_other']});

    await libraryDao.add(manga.id.value);
    await libraryDao.add(otherMangaId);

    final source = await supportDir.createTemp('src');
    await fileDao.addFromFile(
      webUrl: 'image_url_a',
      file: source.childFile('a.bin')..writeAsBytesSync(utf8.encode('a')),
    );
    await fileDao.addFromFile(
      webUrl: 'image_url_other',
      file: source.childFile('other.bin')..writeAsBytesSync(utf8.encode('other')),
    );

    await dao.remove(ids: [manga.id.value]);

    expect(
      (await dao.all).map((e) => e.manga?.id),
      equals([otherMangaId]),
    );
    expect(
      (await chapterDao.all).map((e) => e.chapter?.id),
      equals(['chapter_other']),
    );
    expect(
      (await imageDao.all).map((e) => e.chapterId),
      equals(['chapter_other']),
    );
    expect(
      (await db.select(db.fileTables).get()).map((e) => e.webUrl),
      equals(['image_url_other']),
    );

    final libraryMangaIds = await libraryDao.stream.first;
    expect(libraryMangaIds.map((e) => e.manga?.id), equals([otherMangaId]));
    expect(
      (await db.select(db.libraryTables).get()).map((e) => e.mangaId),
      equals([otherMangaId]),
    );
  });

  // Issue #206: the title+source fallback in adds() must only match rows
  // whose stored webUrl lives on the same host as the incoming one, so a
  // moved source's new-domain results insert a fresh manga instead of
  // silently relinking the user's saved copy.
  group('adds title+source fallback', () {
    test('same title+source on a different host inserts a new row', () async {
      const stored = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
        webUrl: Value('https://old.com/t'),
      );
      const incoming = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
        webUrl: Value('https://new.com/t'),
      );

      await dao.adds(values: {stored: const []});
      await dao.adds(values: {incoming: const []});

      final rows = await dao.all;
      expect(rows, hasLength(2));
      expect(
        rows.map((e) => e.manga?.webUrl),
        containsAll(<String>['https://old.com/t', 'https://new.com/t']),
      );
    });

    test('same host, different path still updates the existing row', () async {
      const stored = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
        webUrl: Value('https://old.com/series/t'),
      );
      const incoming = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
        webUrl: Value('https://www.old.com/comics/t'),
      );

      await dao.adds(values: {stored: const []});
      await dao.adds(values: {incoming: const []});

      final rows = await dao.all;
      expect(rows, hasLength(1));
      expect(rows.single.manga?.webUrl, equals('https://www.old.com/comics/t'));
    });

    test('stored null webUrl still matches by title+source', () async {
      const stored = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
      );
      const incoming = MangaTablesCompanion(
        title: Value('T'),
        source: Value('S'),
        webUrl: Value('https://new.com/t'),
      );

      await dao.adds(values: {stored: const []});
      await dao.adds(values: {incoming: const []});

      final rows = await dao.all;
      expect(rows, hasLength(1));
      expect(rows.single.manga?.webUrl, equals('https://new.com/t'));
    });
  });

  // Issue #262: a web address that is already stored decides the row id, and
  // the title is only used for rows that carry no id.
  group('Known manga (#262)', () {
    const stored = MangaTablesCompanion(
      id: Value('m1'),
      title: Value('Old'),
      webUrl: Value('https://host.com/m'),
      source: Value('S'),
    );

    // Older scripts stored "Action," (#325): a sync must not keep both names.
    for (final (name, title) in [('unchanged', 'Old'), ('changed', 'New')]) {
      test('a stored name with a comma joins the new one, $name row', () async {
        await dao.adds(values: {stored: const ['Action,', 'Drama']});

        final results = await dao.adds(
          values: {
            stored.copyWith(title: Value(title)): const ['Action', 'Drama'],
          },
        );

        expect(
          results.single.tags.map((e) => e.name),
          unorderedEquals(['Action', 'Drama']),
        );
        expect(
          (await dao.all).single.tags.map((e) => e.name),
          unorderedEquals(['Action', 'Drama']),
        );
      });
    }

    // A user's copy of the old script still sends "Action," (#325).
    test('an incoming name with a comma joins the stored one', () async {
      await dao.adds(values: {stored: const ['Action']});

      final results = await dao.adds(values: {stored: const ['Action,']});

      expect(results.single.tags.map((e) => e.name), ['Action']);
      expect((await dao.all).single.tags.map((e) => e.name), ['Action']);
    });

    // A source can remove a genre or change the order (#327). The first genre
    // matters: Similar searches with it.
    group('genres (#327)', () {
      List<String> names(List<MangaModel> rows) {
        return [...rows.single.tags.map((e) => e.name)];
      }

      for (final (name, title) in [('unchanged', 'Old'), ('changed', 'New')]) {
        final incoming = stored.copyWith(title: Value(title));

        test('a complete list replaces them and their order, $name row', () async {
          await dao.adds(values: {stored: const ['Action', 'Drama', 'Horror']});

          final results = await dao.adds(
            values: {incoming: const ['Drama', 'Comedy', 'Action']},
            tagsComplete: true,
          );

          expect(names(results), ['Drama', 'Comedy', 'Action']);
          expect(names(await dao.all), ['Drama', 'Comedy', 'Action']);
        });

        test('a partial list goes to the end, $name row', () async {
          await dao.adds(values: {stored: const ['Action', 'Drama']});

          final results = await dao.adds(
            values: {incoming: const ['Comedy', 'Drama']},
          );

          expect(names(results), ['Action', 'Drama', 'Comedy']);
          expect(names(await dao.all), ['Action', 'Drama', 'Comedy']);
        });

        // A script that no longer finds the genres also gives an empty list.
        test('an empty complete list deletes nothing, $name row', () async {
          await dao.adds(values: {stored: const ['Action', 'Drama']});

          final results = await dao.adds(
            values: {incoming: const []},
            tagsComplete: true,
          );

          expect(names(results), ['Action', 'Drama']);
          expect(names(await dao.all), ['Action', 'Drama']);
        });

        // For example a script that splits an empty text at its commas.
        test('a complete list of blank names deletes nothing, $name '
            'row', () async {
          await dao.adds(values: {stored: const ['Action', 'Drama']});

          final results = await dao.adds(
            values: {incoming: const ['', ' ', ',']},
            tagsComplete: true,
          );

          expect(names(results), ['Action', 'Drama']);
          expect(names(await dao.all), ['Action', 'Drama']);
        });

        for (final tagsComplete in [true, false]) {
          test('the same list writes no genre, $name row, '
              'complete: $tagsComplete', () async {
            await dao.adds(values: {stored: const ['Action', 'Drama']});
            await pumpEventQueue();
            final updates = <Set<TableUpdate>>[];
            final subscription = db
                .tableUpdates(
                  TableUpdateQuery.onAllTables([
                    db.relationshipTables,
                    db.tagTables,
                  ]),
                )
                .listen(updates.add);
            addTearDown(subscription.cancel);

            final results = await dao.adds(
              values: {incoming: const ['Action', 'Drama']},
              tagsComplete: tagsComplete,
            );
            await pumpEventQueue();

            expect(names(results), ['Action', 'Drama']);
            expect(updates, isEmpty);
          });
        }
      }

      test('a title that gets its source links the genres of that '
          'source', () async {
        await dao.adds(
          values: {
            stored.copyWith(source: const Value.absent()): const ['Action'],
          },
        );

        final results = await dao.adds(
          values: {stored: const ['Action']},
          tagsComplete: true,
        );

        expect(results.single.tags.single.source, 'S');
        expect((await dao.all).single.tags.single.source, 'S');
      });
    });

    test('a known web address keeps its id', () async {
      await dao.adds(values: {stored: const ['Action']});
      await chapterDao.adds(
        values: {
          const ChapterTablesCompanion(
            id: Value('c1'),
            mangaId: Value('m1'),
            webUrl: Value('https://host.com/m/1'),
          ): const [],
        },
      );
      await libraryDao.add('m1');

      final results = await dao.adds(
        values: {
          stored.copyWith(
            id: const Value('m2'),
            title: const Value('New'),
          ): const [],
        },
      );

      expect(results.single.manga?.id, 'm1');
      final row = (await dao.all).single;
      expect(row.manga?.id, 'm1');
      expect(row.manga?.title, 'New');
      expect(row.tags.map((e) => e.name), ['Action']);
      expect((await chapterDao.all).single.chapter?.mangaId, 'm1');
      expect((await libraryDao.stream.first).single.manga?.id, 'm1');
    });

    test('an unchanged row with a new id is not written', () async {
      final before = DateTime.utc(2026, 1, 1);
      await dao.adds(
        values: {stored.copyWith(updatedAt: Value(before)): const []},
      );

      final results = await dao.adds(
        values: {
          stored.copyWith(
            id: const Value('m2'),
            updatedAt: Value(DateTime.utc(2026, 2, 1)),
          ): const [],
        },
      );

      expect(results.single.manga?.id, 'm1');
      final row = (await dao.all).single;
      expect(row.manga?.updatedAt.toUtc(), before);
    });

    for (final oneCall in [true, false]) {
      final calls = oneCall ? 'one call' : 'two calls';

      test('two titles with the same name stay two rows in $calls', () async {
        const first = MangaTablesCompanion(
          id: Value('md-1'),
          title: Value('Same'),
          description: Value('First'),
          webUrl: Value('https://mangadex.org/title/md-1'),
          source: Value('Manga Dex'),
        );
        const second = MangaTablesCompanion(
          id: Value('md-2'),
          title: Value('Same'),
          webUrl: Value('https://mangadex.org/title/md-2'),
          source: Value('Manga Dex'),
        );

        if (oneCall) {
          await dao.adds(values: {first: const ['Action'], second: const []});
        } else {
          await dao.adds(values: {first: const ['Action']});
          await dao.adds(values: {second: const []});
        }

        final rows = {for (final row in await dao.all) row.manga?.id: row};
        expect(rows.keys, unorderedEquals(['md-1', 'md-2']));
        // The second title takes nothing from the first one.
        expect(rows['md-1']?.manga?.description, 'First');
        expect(rows['md-2']?.manga?.description, isNull);
        expect(rows['md-2']?.tags, isEmpty);
      });
    }

    for (final order in ['known first', 'new first']) {
      test('a saved manga stays apart from its namesake, $order', () async {
        const known = MangaTablesCompanion(
          title: Value('Old'),
          webUrl: Value('https://host.com/m'),
          source: Value('S'),
        );
        final namesake = known.copyWith(
          webUrl: const Value('https://host.com/namesake'),
        );
        await dao.adds(values: {stored: const []});
        await libraryDao.add('m1');

        final results = await dao.adds(
          values: {
            for (final value
                in order == 'known first'
                    ? [known, namesake]
                    : [namesake, known])
              value: const [],
          },
        );

        expect(results.map((e) => e.manga?.id).toSet(), hasLength(2));
        final rows = {
          for (final row in await dao.all) row.manga?.webUrl: row.manga?.id,
        };
        expect(rows, hasLength(2));
        expect(rows['https://host.com/m'], 'm1');
        expect(rows['https://host.com/namesake'], isNot('m1'));
        final library = (await libraryDao.stream.first).single.manga;
        expect(library?.id, 'm1');
        expect(library?.webUrl, 'https://host.com/m');
      });
    }

    test('the same manga twice in one call', () async {
      final value = stored.copyWith(id: const Value.absent());

      final results = await dao.adds(
        values: {
          value: const ['Action'],
          value.copyWith(title: const Value('New')): const ['Drama'],
        },
      );

      final row = (await dao.all).single;
      expect(row.manga?.title, 'New');
      expect(row.tags.map((e) => e.name), unorderedEquals(['Action', 'Drama']));
      expect(results.map((e) => e.manga?.id), [row.manga?.id, row.manga?.id]);
    });

    test('the id wins and an address of another row stays there', () async {
      final other = stored.copyWith(
        id: const Value('m2'),
        webUrl: const Value('https://host.com/other'),
      );
      await dao.adds(values: {stored: const [], other: const []});

      final results = await dao.adds(
        values: {
          other.copyWith(
            id: const Value('m1'),
            title: const Value('New'),
          ): const [],
        },
      );

      expect(results.single.manga?.id, 'm1');
      expect(
        (await dao.all).map(
          (e) => (e.manga?.id, e.manga?.title, e.manga?.webUrl),
        ),
        unorderedEquals([
          ('m1', 'New', 'https://host.com/m'),
          ('m2', 'Old', 'https://host.com/other'),
        ]),
      );
    });

    test('ids that move between known addresses do not fail', () async {
      final other = stored.copyWith(
        id: const Value('m2'),
        webUrl: const Value('https://host.com/other'),
      );
      await dao.adds(values: {stored: const [], other: const []});

      await dao.adds(
        values: {
          stored.copyWith(id: const Value('m3')): const [],
          other.copyWith(id: const Value('m1')): const [],
        },
      );

      expect(
        (await dao.all).map((e) => (e.manga?.id, e.manga?.webUrl)),
        unorderedEquals([
          ('m1', 'https://host.com/m'),
          ('m2', 'https://host.com/other'),
        ]),
      );
    });
  });

  test('removing a manga keeps images another chapter uses (#262)', () async {
    // The shared address has another order in each chapter: the image table
    // also has a unique key on the address and the order.
    const images = {
      'a': ['shared', 'only_a'],
      'b': ['only_b', 'shared'],
    };
    for (final MapEntry(key: id, value: urls) in images.entries) {
      await dao.adds(
        values: {
          MangaTablesCompanion(id: Value(id), title: Value(id)): const [],
        },
      );
      await chapterDao.adds(
        values: {
          ChapterTablesCompanion(
            id: Value('chapter_$id'),
            mangaId: Value(id),
            webUrl: Value('chapter_url_$id'),
          ): urls,
        },
      );
    }
    final source = await supportDir.createTemp('src');
    final file = source.childFile('page.bin');
    await file.writeAsBytes(utf8.encode('page'));
    for (final url in ['shared', 'only_a', 'only_b']) {
      await fileDao.addFromFile(webUrl: url, file: file);
    }
    Future<List<String>> files() async => [
      for (final e in await db.select(db.fileTables).get()) e.webUrl,
    ];

    await dao.remove(ids: ['a']);
    expect(await files(), unorderedEquals(['shared', 'only_b']));

    await dao.remove(ids: ['b']);
    expect(await files(), isEmpty);
  });

  group('Manga Dao Test', () {
    setUp(() async {
      await dao.adds(values: {for (final (manga, tags) in mangas) manga: tags});
    });

    group('Specific Cases', () {
      test('Add tags to existing manga', () async {
        final (manga, tags) = ([...mangas]..shuffle()).first;
        const newTag = 'tag_name_new';
        final newTags = [...tags, newTag];

        await dao.adds(values: {manga: newTags});

        expect((await dao.search(ids: [manga.id.value])).length, equals(1));
        expect(
          (await dao.search(titles: [manga.title.value!])).length,
          equals(1),
        );
        expect(
          (await dao.search(coverUrls: [manga.coverUrl.value!])).length,
          equals(1),
        );
        expect(
          (await dao.search(statuses: [manga.status.value!])).length,
          equals(1),
        );
        expect(
          (await dao.search(webUrls: [manga.webUrl.value!])).length,
          equals(1),
        );
        expect(
          (await dao.search(authors: [manga.author.value!])).length,
          equals(1),
        );
        expect(
          (await dao.search(descriptions: [manga.description.value!])).length,
          equals(1),
        );
        expect((await dao.search(tags: [newTag])).length, equals(1));
      });

      test('Update existing manga', () async {
        final (manga, tags) = ([...mangas]..shuffle()).first;
        final updatedManga = manga.copyWith(title: Value('${manga.title.value}_updated'));

        await dao.adds(values: {updatedManga: tags});

        final result = await dao.search(ids: [manga.id.value]);
        expect(result.first.manga?.title, equals('${manga.title.value}_updated'));
      });

      test('Upserting an existing manga keeps its children (#137)', () async {
        final (manga, tags) = mangas.first;
        final mangaId = manga.id.value;

        final chapter = ChapterTablesCompanion(
          id: const Value('chapter_upsert'),
          mangaId: Value(mangaId),
          title: const Value('chapter_title'),
          webUrl: const Value('chapter_web_url'),
        );
        await chapterDao.adds(values: {
          chapter: ['image_url_upsert_a', 'image_url_upsert_b'],
        });
        await libraryDao.add(mangaId);

        // Any non-timestamp field change makes shouldUpdate true, which
        // used to run INSERT OR REPLACE — with FK cascades ON that deleted
        // and re-inserted the row, cascading away every child.
        final updated = manga.copyWith(
          status: const Value('status_updated'),
        );
        await dao.adds(values: {updated: tags});

        final stored = await dao.search(ids: [mangaId]);
        expect(stored.first.manga?.status, equals('status_updated'));

        final chapters = await chapterDao.search(mangaIds: [mangaId]);
        expect(chapters.map((e) => e.chapter?.id), equals(['chapter_upsert']));
        expect(chapters.first.images, hasLength(2));

        expect(
          (await db.select(db.libraryTables).get()).map((e) => e.mangaId),
          equals([mangaId]),
        );
        expect(
          (await tagDao.search(names: [...tags])).map((e) => e.name),
          containsAll(tags),
        );
      });
    });

    group('With New Value', () {
      final (manga, tags) = (
        const MangaTablesCompanion(
          id: Value('manga_new'),
          title: Value('title_new'),
          coverUrl: Value('cover_url_new'),
          status: Value('status_new'),
          author: Value('value_new'),
          description: Value('description_new'),
          webUrl: Value('web_url_new'),
          source: Value('source_new'),
        ),
        List.generate(10, (index) => 'name_new_$index'),
      );

      test('Add Value', () async {
        await dao.adds(values: {manga: tags});
        expect((await dao.all).length, equals(mangas.length + 1));
        expect((await tagDao.all).length, equals((mangas.length + 1) * 10));
      });

      group('Search Value', () {
        test('By Id', () async {
          expect((await dao.search(ids: [manga.id.value])).length, equals(0));
        });
        test('By Title', () async {
          expect(
            (await dao.search(titles: [manga.title.value!])).length,
            equals(0),
          );
        });
        test('By Cover Url', () async {
          expect(
            (await dao.search(coverUrls: [manga.coverUrl.value!])).length,
            equals(0),
          );
        });
        test('By Status', () async {
          expect(
            (await dao.search(statuses: [manga.status.value!])).length,
            equals(0),
          );
        });
        test('By Author', () async {
          final result = await dao.search(authors: [manga.author.value!]);
          expect(result.length, equals(0));
        });
        test('By Web Url', () async {
          final result = await dao.search(webUrls: [manga.webUrl.value!]);
          expect(result.length, equals(0));
        });
        test('By Description', () async {
          expect(
            (await dao.search(descriptions: [manga.description.value!])).length,
            equals(0),
          );
        });
      });
    });

    group('With Old Value', () {
      final (manga, tags) = ([...mangas]..shuffle()).first;

      test('Add Value', () async {
        await dao.adds(values: {manga: tags});
        expect((await dao.all).length, equals(mangas.length));
        expect((await tagDao.all).length, equals(mangas.length * 10));
      });

      group('Search Value', () {
        test('By Id', () async {
          expect((await dao.search(ids: [manga.id.value])).length, equals(1));
        });
        test('By Title', () async {
          expect(
            (await dao.search(titles: [manga.title.value!])).length,
            equals(1),
          );
        });
        test('By Cover Url', () async {
          expect(
            (await dao.search(coverUrls: [manga.coverUrl.value!])).length,
            equals(1),
          );
        });
        test('By Status', () async {
          expect(
            (await dao.search(statuses: [manga.status.value!])).length,
            equals(1),
          );
        });
        test('By Author', () async {
          final result = await dao.search(authors: [manga.author.value!]);
          expect(result.length, equals(1));
        });
        test('By Web Url', () async {
          final result = await dao.search(webUrls: [manga.webUrl.value!]);
          expect(result.length, equals(1));
        });
        test('By Description', () async {
          expect(
            (await dao.search(descriptions: [manga.description.value!])).length,
            equals(1),
          );
        });
      });
    });
  });
}
