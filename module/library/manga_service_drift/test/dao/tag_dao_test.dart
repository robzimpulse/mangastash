import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';

void main() {
  late AppDatabase db;
  late TagDao dao;

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    dao = TagDao(db);
  });

  final values = List.generate(
    10,
    (index) => TagTablesCompanion(
      id: Value(index),
      tagId: Value('tag_id_$index'),
      name: Value('name_$index'),
    ),
  );

  tearDown(() => db.close());

  group('Tag Dao Test', () {
    setUp(() async {
      await dao.adds(values: values);
    });

    tearDown(() async => await db.clear());

    group('With New Value', () {
      const value = TagTablesCompanion(
        id: Value(11),
        tagId: Value('tag_id_new'),
        name: Value('name_new'),
      );

      group('Search Value', () {
        test('By Name', () async {
          expect(
            (await dao.search(names: [value.name.value])).length,
            equals(0),
          );
        });

        test('By Id', () async {
          expect((await dao.search(ids: [value.id.value])).length, equals(0));
        });
      });

      group('Remove Value', () {
        test('By Name', () async {
          expect(
            (await dao.remove(names: [value.name.value])).length,
            equals(0),
          );

          expect((await dao.all).length, equals(values.length));
        });

        test('By Id', () async {
          expect((await dao.remove(ids: [value.id.value])).length, equals(0));
          expect((await dao.all).length, equals(values.length));
        });
      });

      test('Add Value', () async {
        await dao.adds(values: [value]);
        expect((await dao.all).length, equals(values.length + 1));
      });
    });

    group('With Existing Value', () {
      final value = (values..shuffle()).first;

      group('Search Value', () {
        test('By Name', () async {
          expect(
            (await dao.search(names: [value.name.value])).length,
            equals(1),
          );
        });

        test('By Id', () async {
          expect((await dao.search(ids: [value.id.value])).length, equals(1));
        });
      });

      group('Remove Value', () {
        test('By Name', () async {
          expect(
            (await dao.remove(names: [value.name.value])).length,
            equals(1),
          );

          expect((await dao.all).length, equals(values.length - 1));
        });

        test('By Id', () async {
          expect((await dao.remove(ids: [value.id.value])).length, equals(1));
          expect((await dao.all).length, equals(values.length - 1));
        });
      });

      group('Add Value', () {
        test('With same value', () async {
          await dao.adds(values: [value]);
          expect((await dao.all).length, equals(values.length));
        });

        test('With different id', () async {
          await dao.adds(
            values: [value.copyWith(id: const Value(11))],
          );
          expect((await dao.all).length, equals(values.length));
        });

        test('With different tag id', () async {
          await dao.adds(
            values: [value.copyWith(tagId: const Value('tag_id_new'))],
          );
          expect((await dao.all).length, equals(values.length));
        });

        test('With different name', () async {
          await dao.adds(
            values: [value.copyWith(name: const Value('name_new'))],
          );
          expect((await dao.all).length, equals(values.length));
        });
      });
    });

    group('Attach and Detach', () {
      test('attach and detach', () async {
        final manga = MangaTablesCompanion(
          id: const Value('m1'),
          title: const Value('title'),
          source: const Value('src'),
          createdAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        );
        await db.into(db.mangaTables).insert(manga);

        final tag = TagTablesCompanion(
          id: const Value(99),
          tagId: const Value('tag1'),
          name: const Value('Name'),
          source: const Value('src'),
          createdAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        );
        await dao.adds(values: [tag]);

        await dao.attach(mangaId: 'm1', tagId: 99);

        await dao.attach(mangaId: 'm1', tagId: 99);

        await dao.detach(mangaId: 'm1', tagId: 99);
        await dao.detach(mangaId: 'm1');
      });

      test('adds with tagId and source fallback', () async {
        final tag = TagTablesCompanion(
          tagId: const Value('tag2'),
          name: const Value('Name2'),
          source: const Value('src2'),
          createdAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        );
        await dao.adds(values: [tag]);
        await dao.adds(values: [tag.copyWith(name: const Value('Name3'))]);
      });
    });

    group('Upsert Keeps Relationships (#137)', () {
      test('renaming a tag keeps its manga relationships', () async {
        final manga = MangaTablesCompanion(
          id: const Value('m1'),
          title: const Value('title'),
          createdAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        );
        await db.into(db.mangaTables).insert(manga);

        const tag = TagTablesCompanion(
          id: Value(99),
          tagId: Value('tag1'),
          name: Value('Name'),
        );
        final added = await dao.adds(values: [tag]);
        await dao.attach(mangaId: 'm1', tagId: added.single.id);

        // A name change used to REPLACE the tag row and cascade-delete
        // its relationship rows across all manga.
        await dao.adds(values: [tag.copyWith(name: const Value('Renamed'))]);

        final relationships = await db.select(db.relationshipTables).get();
        expect(
          relationships.map((e) => e.mangaId),
          equals(['m1']),
        );
        expect(
          (await dao.search(names: ['Renamed'])).single.id,
          equals(added.single.id),
        );
      });
    });

    // Scraped sources derive tag ids from genre slugs, so different sources
    // emit the same (tagId, name) pair — uniqueness must be per source.
    group('Same Tag Across Sources', () {
      TagTablesCompanion action(String source, {String? tagId}) {
        return TagTablesCompanion(
          tagId: Value.absentIfNull(tagId),
          name: const Value('Action'),
          source: Value(source),
        );
      }

      test('Keeps One Row Per Source', () async {
        await dao.adds(values: [action('Manga Katana', tagId: 'action')]);
        await dao.adds(values: [action('Asura Scans', tagId: 'action')]);

        final rows = await dao.search(names: ['Action']);
        expect(
          rows.map((e) => (e.tagId, e.source)),
          unorderedEquals([
            ('action', 'Manga Katana'),
            ('action', 'Asura Scans'),
          ]),
        );
      });

      test('Upgrades Name-Only Row When Another Source Has The Pair', () async {
        await dao.adds(values: [action('Manga Katana', tagId: 'action')]);
        final nameOnly = await dao.adds(values: [action('Asura Scans')]);

        final upgraded = await dao.adds(
          values: [action('Asura Scans', tagId: 'action')],
        );

        expect(upgraded.single.id, equals(nameOnly.single.id));
        expect(upgraded.single.tagId, equals('action'));
        expect(
          (await dao.search(sources: ['Manga Katana'])).single.tagId,
          equals('action'),
        );
      });
    });

    // A title page gives names only, so a source can have a row with the id and
    // the old name, and a second row with the new name.
    group('Renamed Genre (#363)', () {
      late MangaDao mangaDao;

      setUp(() => mangaDao = MangaDao(db));

      Future<void> addManga(String id, List<String> genres) {
        return mangaDao.adds(
          values: {
            MangaTablesCompanion(
              id: Value(id),
              title: Value(id),
              webUrl: Value('https://s.com/$id'),
              source: const Value('S'),
            ): genres,
          },
        );
      }

      Future<List<String>> genresOf(String id) async {
        final manga = (await mangaDao.search(ids: [id])).single;
        return [...manga.tags.map((e) => e.name)];
      }

      test('a genre renamed to a stored name becomes one row', () async {
        await addManga('both', ['Action', 'Sci-fi', 'Drama', 'Sci fi']);
        await addManga('old', ['Action', 'Sci fi', 'Drama']);
        await addManga('name', ['Action', 'Sci-fi', 'Drama']);
        final other = await dao.adds(
          values: const [
            TagTablesCompanion(name: Value('Sci-fi'), source: Value('T')),
          ],
        );
        const genre = TagTablesCompanion(
          tagId: Value('sci-fi'),
          name: Value('Sci fi'),
          source: Value('S'),
        );
        final stored = await dao.adds(values: const [genre]);

        final renamed = await dao.adds(
          values: [genre.copyWith(name: const Value('Sci-fi'))],
        );

        expect(renamed.single.id, stored.single.id);
        final rows = await dao.search(names: ['Sci-fi', 'Sci fi']);
        expect(
          rows.map((e) => (e.id, e.tagId, e.name, e.source)),
          unorderedEquals([
            (stored.single.id, 'sci-fi', 'Sci-fi', 'S'),
            (other.single.id, null, 'Sci-fi', 'T'),
          ]),
        );
        // The order of the links is the order of the genres (#327).
        expect(await genresOf('both'), ['Action', 'Drama', 'Sci-fi']);
        expect(await genresOf('old'), ['Action', 'Sci-fi', 'Drama']);
        expect(await genresOf('name'), ['Action', 'Sci-fi', 'Drama']);
      });

      // The row with the new name is another genre that gets its own new name
      // later in the same list.
      for (final (title, names) in const [
        ('swap their names', ['Mature', 'Adult']),
        ('pass a name on', ['Mature', 'Explicit']),
      ]) {
        for (final order in const [
          [0, 1],
          [1, 0],
        ]) {
          test('two genres that $title stay two genres, $order', () async {
            const ids = ['adult', 'mature'];
            TagTablesCompanion genre(int index, String name) {
              return TagTablesCompanion(
                tagId: Value(ids[index]),
                name: Value(name),
                source: const Value('S'),
              );
            }

            await dao.adds(values: [genre(0, 'Adult'), genre(1, 'Mature')]);
            await addManga('both', ['Adult', 'Mature']);
            await addManga('second', ['Mature']);

            await dao.adds(
              values: [for (final i in order) genre(i, names[i])],
            );

            expect(await genresOf('both'), names);
            expect(await genresOf('second'), [names[1]]);
            final rows = await dao.search(sources: ['S']);
            expect(
              rows.map((e) => (e.tagId, e.name)),
              unorderedEquals([('adult', names[0]), ('mature', names[1])]),
            );
          });
        }
      }
    });

    group('Unchanged Tag (#262)', () {
      for (final source in ['Asura Scans', null]) {
        test('an unchanged tag is not written, source $source', () async {
          final before = DateTime.utc(2026, 1, 1);
          final tag = TagTablesCompanion(
            name: const Value('Drama'),
            source: Value.absentIfNull(source),
            updatedAt: Value(before),
          );
          final added = await dao.adds(values: [tag]);

          final again = await dao.adds(
            values: [
              tag.copyWith(updatedAt: Value(DateTime.utc(2026, 2, 1))),
            ],
          );

          expect(again.single.id, added.single.id);
          final row = (await dao.search(names: ['Drama'])).single;
          expect(row.id, added.single.id);
          expect(row.updatedAt.toUtc(), before);
        });
      }

      test('a NULL-source tag twice in one call', () async {
        const tag = TagTablesCompanion(name: Value('Drama'));

        final results = await dao.adds(values: [tag, tag]);

        final row = (await dao.search(names: ['Drama'])).single;
        expect(results.map((e) => e.id), [row.id, row.id]);
      });
    });
  });
}
