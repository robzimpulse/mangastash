// Tests for SourceRegistry (issue #115, spec §8): resolution of shipped assets
// vs DB rows, status computation, ordering, save validation, reset/delete and
// stream emissions, plus the SourceExternal adapters it exposes (values,
// fromName, fromHost; issue #115 Task 10). Uses a real in-memory AppDatabase
// (MemoryExecutor) with the real SourceScriptDao, a map-backed loadAsset
// standing in for rootBundle, and a mocktail RunSourceScriptUseCase.
// Run: fvm flutter test test/manager/source_registry_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/extension/source_moved_extension.dart';
import 'package:domain_manga/src/manager/source_registry.dart';
import 'package:domain_manga/src/model/source_entry.dart';
import 'package:domain_manga/src/sources/manga_dex_source_external.dart';
import 'package:domain_manga/src/sources/script_source_external.dart';
import 'package:domain_manga/src/sources/sources.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';

class MockRunSourceScriptUseCase extends Mock
    implements RunSourceScriptUseCase {}

String script({
  required String id,
  required String name,
  int version = 1,
  int contract = 1,
  String body = '',
  List<String>? hosts,
}) {
  return '// ==MangaStashSource==\n'
      '// {"id": "$id", "name": "$name", "baseUrl": "https://$id.com", '
      '"version": $version, "contract": $contract, '
      '"hosts": ${jsonEncode(hosts ?? ['$id.com'])}}\n'
      '// ==/MangaStashSource==\n'
      '$body\n';
}

const names = {
  'asura-scans': 'Asura Scans',
  'weeb-central': 'Weeb Central',
  'manga-katana': 'Manga Katana',
  'manhua-plus': 'Manhua Plus',
};

Map<String, String> assets({int asuraVersion = 2}) {
  return {
    for (final id in shippedSourceIds)
      'packages/domain_manga/assets/sources/$id.js': script(
        id: id,
        name: names[id]!,
        version: id == 'asura-scans' ? asuraVersion : 1,
        body: '// shipped',
      ),
  };
}

void main() {
  late AppDatabase db;
  late SourceScriptDao dao;
  late Map<String, String> assetMap;
  final registries = <SourceRegistry>[];

  Future<SourceRegistry> create() async {
    final registry = await SourceRegistry.create(
      dao: dao,
      runner: MockRunSourceScriptUseCase(),
      loadAsset: (path) async {
        final asset = assetMap[path];
        if (asset == null) throw StateError('missing asset $path');
        return asset;
      },
    );
    registries.add(registry);
    return registry;
  }

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    dao = SourceScriptDao(db);
    assetMap = assets();
  });

  tearDown(() async {
    for (final registry in registries) {
      await registry.close();
    }
    registries.clear();
    await db.close();
  });

  group('sourceNameOf (#332)', () {
    test('finds the source of a listed host and of its domain', () async {
      final registry = await create();
      await registry.save(
        script(id: 'one', name: 'One', hosts: ['one.com', 'cdn.two.com']),
      );

      expect(registry.sourceNameOf('one.com'), 'One');
      expect(registry.sourceNameOf('i1.one.com'), 'One');
      expect(registry.sourceNameOf('img.two.com'), 'One');
      expect(registry.sourceNameOf('unknown.com'), isNull);
    });

    test('a listed host wins over the domain of another source', () async {
      final registry = await create();
      await registry.save(
        script(id: 'one', name: 'One', hosts: ['a.shared.com']),
      );
      await registry.save(
        script(id: 'two', name: 'Two', hosts: ['b.shared.com']),
      );

      expect(registry.sourceNameOf('b.shared.com'), 'Two');
      expect(registry.sourceNameOf('c.shared.com'), 'One');
    });

    test('an edited script applies at once', () async {
      final registry = await create();
      await registry.save(script(id: 'one', name: 'One', hosts: ['old.com']));
      await registry.save(script(id: 'one', name: 'One', hosts: ['new.com']));

      expect(registry.sourceNameOf('old.com'), isNull);
      expect(registry.sourceNameOf('new.com'), 'One');
    });
  });

  group('refererOf', () {
    test('is the site of the source, also for its image hosts', () async {
      final registry = await create();
      await registry.save(
        script(id: 'one', name: 'One', hosts: ['one.com', 'cdn.two.com']),
      );

      expect(registry.refererOf('one.com'), 'https://one.com/');
      expect(registry.refererOf('i1.one.com'), 'https://one.com/');
      expect(registry.refererOf('cdn.two.com'), 'https://one.com/');
    });

    test('is null for another site with the same ending (#379)', () async {
      final registry = await create();
      await registry.save(
        script(id: 'one', name: 'One', hosts: ['m.site-a.co.uk']),
      );

      expect(registry.refererOf('img.site-a.co.uk'), 'https://one.com/');
      expect(registry.refererOf('img.site-b.co.uk'), isNull);
    });

    test('has no path, also when the address of the source has one', () async {
      final registry = await create();
      await registry.save(
        script(
          id: 'one',
          name: 'One',
        ).replaceFirst('https://one.com', 'https://one.com/en/'),
      );

      expect(registry.refererOf('one.com'), 'https://one.com/');
    });

    test('is null for Manga Dex and for an unknown host', () async {
      final registry = await create();

      expect(registry.refererOf('uploads.mangadex.org'), isNull);
      expect(registry.refererOf('mangadex.org'), isNull);
      expect(registry.refererOf('a1.mangadex.network'), isNull);
      expect(registry.refererOf('unknown.com'), isNull);
    });
  });

  group('create', () {
    test('with no rows exposes the 4 shipped ids in order', () async {
      final registry = await create();

      final entries = registry.entries.value;
      expect(entries.map((e) => e.script.id), shippedSourceIds);
      expect(entries.map((e) => e.status), everyElement(SourceStatus.shipped));
      expect(entries.map((e) => e.script.name), names.values);
    });

    test(
      'skips a shipped asset with a broken header without throwing',
      () async {
        assetMap['packages/domain_manga/assets/sources/weeb-central.js'] =
            'not a header';

        final registry = await create();

        expect(registry.entries.value.map((e) => e.script.id), [
          'asura-scans',
          'manga-katana',
          'manhua-plus',
        ]);
      },
    );

    test('skips a shipped asset that cannot be loaded', () async {
      assetMap.remove('packages/domain_manga/assets/sources/manhua-plus.js');

      final registry = await create();

      expect(registry.entries.value, hasLength(3));
    });

    test('skips a shipped asset with an unsupported contract', () async {
      assetMap['packages/domain_manga/assets/sources/weeb-central.js'] =
          script(id: 'weeb-central', name: 'Weeb Central', contract: 2);

      final registry = await create();

      expect(registry.entries.value.map((e) => e.script.id), [
        'asura-scans',
        'manga-katana',
        'manhua-plus',
      ]);
    });

    test('quarantines a stored row with an unsupported contract', () async {
      // A row written by a NEWER app version after a contract bump must not
      // execute against an incompatible runtime (review on #194): it is
      // skipped at load, like a row that fails to parse.
      await dao.upsert(
        SourceScriptTablesCompanion.insert(
          id: 'future',
          name: 'Future',
          code: script(id: 'future', name: 'Future', contract: 2),
          version: 1,
          origin: SourceScriptOrigin.custom,
        ),
      );

      final registry = await create();

      expect(
        registry.entries.value.map((e) => e.script.id),
        isNot(contains('future')),
      );
    });

    test('a broken row of a shipped id falls back to the bundled script', () async {
      // Quarantining must not make the source vanish: without the bundled
      // fallback it would disappear from the Sources screen (no Reset) and
      // every library manga of that source would fail (review on #194).
      await dao.upsert(
        SourceScriptTablesCompanion.insert(
          id: 'asura-scans',
          name: 'Asura Scans',
          code: 'not a header',
          version: 2,
          origin: SourceScriptOrigin.shippedEdited,
        ),
      );

      final registry = await create();

      final entry = registry.entries.value.firstWhere(
        (e) => e.script.id == 'asura-scans',
      );
      expect(entry.status, SourceStatus.shipped);
      expect(
        entry.script.code,
        assetMap['packages/domain_manga/assets/sources/asura-scans.js'],
      );
      expect(entry.shipped, isNotNull);
    });

    test(
      'a newer-contract row of a shipped id falls back to the bundled script',
      () async {
        await dao.upsert(
          SourceScriptTablesCompanion.insert(
            id: 'weeb-central',
            name: 'Weeb Central',
            code: script(id: 'weeb-central', name: 'Weeb Central', contract: 2),
            version: 1,
            origin: SourceScriptOrigin.shippedEdited,
          ),
        );

        final registry = await create();

        final entry = registry.entries.value.firstWhere(
          (e) => e.script.id == 'weeb-central',
        );
        expect(entry.status, SourceStatus.shipped);
        expect(entry.script.contract, kSupportedSourceContract);
      },
    );

    test('custom entries come after shipped ones, sorted by name', () async {
      final registry = await create();
      await registry.save(script(id: 'zeta', name: 'Zeta'));
      await registry.save(script(id: 'alpha', name: 'Alpha'));

      expect(registry.entries.value.map((e) => e.script.id), [
        ...shippedSourceIds,
        'alpha',
        'zeta',
      ]);
    });
  });

  group('save', () {
    test('shipped edit becomes modified with baseVersion = shipped', () async {
      final registry = await create();

      final saved = await registry.save(
        script(id: 'asura-scans', name: 'Asura Scans', version: 5),
      );

      expect(saved.status, SourceStatus.modified);
      expect(saved.script.version, 5);
      expect(saved.shipped?.version, 2);
      final row = await dao.get('asura-scans');
      expect(row?.baseVersion, 2);
      expect(row?.origin, SourceScriptOrigin.shippedEdited);
      expect(registry.entries.value.first, saved);
    });

    test(
      'shipped edit with lower or equal version is still modified',
      () async {
        final registry = await create();

        final lower = await registry.save(
          script(id: 'asura-scans', name: 'Asura Scans', version: 1),
        );
        expect(lower.status, SourceStatus.modified);
        expect((await dao.get('asura-scans'))?.baseVersion, 2);

        final equal = await registry.save(
          script(
            id: 'asura-scans',
            name: 'Asura Scans',
            version: 2,
            body: '//x',
          ),
        );
        expect(equal.status, SourceStatus.modified);
      },
    );

    test(
      'shipped bump after an edit gives updateAvailable; reset restores',
      () async {
        var registry = await create();
        await registry.save(
          script(id: 'asura-scans', name: 'Asura Scans', version: 5),
        );

        assetMap = assets(asuraVersion: 3);
        registry = await create();

        expect(
          registry.entries.value.first.status,
          SourceStatus.updateAvailable,
        );

        await registry.reset('asura-scans');

        final first = registry.entries.value.first;
        expect(first.status, SourceStatus.shipped);
        expect(
          first.script.code,
          assetMap['packages/domain_manga/assets/sources/asura-scans.js'],
        );
        expect(await dao.get('asura-scans'), null);
      },
    );

    test(
      'rejects a renamed existing id and leaves the DAO untouched',
      () async {
        final registry = await create();

        await expectLater(
          registry.save(script(id: 'asura-scans', name: 'Asura', version: 5)),
          throwsA(
            isA<SourceScriptRejected>().having(
              (e) => e.message,
              'message',
              'Name is locked: expected "Asura Scans"',
            ),
          ),
        );
        expect(await dao.getAll(), isEmpty);
      },
    );

    test('rejects a new id reusing a shipped name or Manga Dex', () async {
      final registry = await create();

      await expectLater(
        registry.save(script(id: 'my-site', name: 'Weeb Central')),
        throwsA(
          isA<SourceScriptRejected>().having(
            (e) => e.message,
            'message',
            'Name "Weeb Central" is already used by another source',
          ),
        ),
      );
      await expectLater(
        registry.save(script(id: 'my-site', name: 'Manga Dex')),
        throwsA(
          isA<SourceScriptRejected>().having(
            (e) => e.message,
            'message',
            contains('already used'),
          ),
        ),
      );
      expect(await dao.getAll(), isEmpty);
    });

    test('accepts a new id as custom with null baseVersion', () async {
      final registry = await create();

      final saved = await registry.save(
        script(id: 'my-site', name: 'Flame Comics'),
      );

      expect(saved.status, SourceStatus.custom);
      expect(saved.shipped, null);
      final row = await dao.get('my-site');
      expect(row?.origin, SourceScriptOrigin.custom);
      expect(row?.baseVersion, null);
    });

    test('rejects the name of another custom entry; allows own name', () async {
      final registry = await create();
      await registry.save(script(id: 'one', name: 'One'));

      await expectLater(
        registry.save(script(id: 'two', name: 'One')),
        throwsA(isA<SourceScriptRejected>()),
      );
      final again = await registry.save(
        script(id: 'one', name: 'One', version: 4),
      );
      expect(again.script.version, 4);
      expect(again.status, SourceStatus.custom);
    });

    test(
      'overwriting a custom id keeps origin custom and baseVersion null',
      () async {
        final registry = await create();
        await registry.save(script(id: 'one', name: 'One'));

        await registry.save(script(id: 'one', name: 'One', version: 3));

        final row = await dao.get('one');
        expect(row?.origin, SourceScriptOrigin.custom);
        expect(row?.baseVersion, null);
        expect(row?.version, 3);
      },
    );

    test('name of a deleted source may be reused', () async {
      final registry = await create();
      await registry.save(script(id: 'one', name: 'One'));
      await registry.delete('one');

      final saved = await registry.save(script(id: 'two', name: 'One'));

      expect(saved.status, SourceStatus.custom);
    });

    test('rejects an unsupported contract before any write', () async {
      final registry = await create();

      await expectLater(
        registry.save(script(id: 'my-site', name: 'My Site', contract: 2)),
        throwsA(
          isA<SourceScriptRejected>().having(
            (e) => e.message,
            'message',
            'Unsupported contract 2; this app supports 1',
          ),
        ),
      );
      expect(await dao.getAll(), isEmpty);
    });

    test(
      'rethrows a malformed header as SourceScriptFormatException',
      () async {
        final registry = await create();

        await expectLater(
          registry.save('// nothing here'),
          throwsA(isA<SourceScriptFormatException>()),
        );
        expect(await dao.getAll(), isEmpty);
      },
    );

    test('concurrent saves with the same new name: exactly one wins', () async {
      final registry = await create();

      final results = await Future.wait([
        registry
            .save(script(id: 'one', name: 'Same'))
            .then<Object>((e) => e)
            .catchError((Object e) => e),
        registry
            .save(script(id: 'two', name: 'Same'))
            .then<Object>((e) => e)
            .catchError((Object e) => e),
      ]);

      expect(results.whereType<SourceEntry>(), hasLength(1));
      expect(results.whereType<SourceScriptRejected>(), hasLength(1));
      expect(await dao.getAll(), hasLength(1));
    });
  });

  group('classify', () {
    test(
      'ReplacesSource for an existing id, NewSource for a new one',
      () async {
        final registry = await create();

        final existing = registry.classify(
          script(id: 'asura-scans', name: 'Whatever'),
        );
        final fresh = registry.classify(script(id: 'my-site', name: 'My Site'));

        expect(existing, isA<ReplacesSource>());
        expect((existing as ReplacesSource).entry.script.id, 'asura-scans');
        expect(fresh, isA<NewSource>());
      },
    );

    test('throws SourceScriptFormatException on unparseable code', () async {
      final registry = await create();

      expect(
        () => registry.classify('garbage'),
        throwsA(isA<SourceScriptFormatException>()),
      );
    });
  });

  group('reset and delete', () {
    test('delete of a shipped id throws StateError', () async {
      final registry = await create();

      expect(() => registry.delete('asura-scans'), throwsStateError);
    });

    test('reset of a custom id throws StateError', () async {
      final registry = await create();
      await registry.save(script(id: 'one', name: 'One'));

      expect(() => registry.reset('one'), throwsStateError);
    });

    test('delete removes a custom row', () async {
      final registry = await create();
      await registry.save(script(id: 'one', name: 'One'));

      await registry.delete('one');

      expect(await dao.get('one'), null);
      expect(registry.entries.value, hasLength(4));
    });
  });

  group('entries stream', () {
    test('emits after each save, reset and delete', () async {
      final registry = await create();
      final emissions = <List<SourceEntry>>[];
      final sub = registry.entries.skip(1).listen(emissions.add);

      await registry.save(
        script(id: 'asura-scans', name: 'Asura Scans', version: 5),
      );
      await pumpEventQueue();
      final afterSave = emissions.length;
      expect(afterSave, greaterThanOrEqualTo(1));
      expect(emissions.last.first.status, SourceStatus.modified);

      await registry.reset('asura-scans');
      await pumpEventQueue();
      expect(emissions.length, greaterThan(afterSave));
      expect(emissions.last.first.status, SourceStatus.shipped);

      await registry.save(script(id: 'one', name: 'One'));
      await pumpEventQueue();
      expect(emissions.last, hasLength(5));

      await registry.delete('one');
      await pumpEventQueue();
      expect(emissions.last, hasLength(4));

      await sub.cancel();
    });

    test('reflects direct dao changes', () async {
      final registry = await create();

      await dao.upsert(
        SourceScriptTablesCompanion.insert(
          id: 'outside',
          name: 'Outside',
          code: script(id: 'outside', name: 'Outside'),
          version: 1,
          origin: SourceScriptOrigin.custom,
        ),
      );
      await pumpEventQueue();

      expect(
        registry.entries.value.map((e) => e.script.id),
        contains('outside'),
      );
    });
  });

  group('adapters', () {
    test('values lists Manga Dex first, then one adapter per entry', () async {
      final registry = await create();

      expect(registry.values.first, isA<MangaDexSourceExternal>());
      expect(
        registry.values.skip(1),
        everyElement(isA<ScriptSourceExternal>()),
      );
      expect(registry.values.map((e) => e.name), [
        'Manga Dex',
        ...names.values,
      ]);
    });

    test(
      'fromName returns the adapter; after save it has the edited code',
      () async {
        final registry = await create();

        final before = registry.fromName('Asura Scans');
        expect(before, isA<ScriptSourceExternal>());
        expect(
          (before as ScriptSourceExternal).script.code,
          contains('shipped'),
        );

        final edited = script(
          id: 'asura-scans',
          name: 'Asura Scans',
          body: '// edited',
        );
        await registry.save(edited);

        final after = registry.fromName('Asura Scans') as ScriptSourceExternal?;
        expect(after?.script.code, edited);
        expect(registry.fromName('Manga Dex'), isA<MangaDexSourceExternal>());
        expect(registry.fromName('Gone Source'), isNull);
      },
    );

    test('fromHost matches the base url host', () async {
      final registry = await create();

      expect(registry.fromHost('asura-scans.com')?.name, 'Asura Scans');
      expect(registry.fromHost('www.mangadex.org')?.name, 'Manga Dex');
      expect(registry.fromHost('unknown.com'), isNull);
    });

    test('fromHost normalises www. and matches script header hosts (#220)', () async {
      // The old fromHost compared `Uri.tryParse(baseUrl)?.host == host`
      // exactly: no `www.` stripping and no look at the script header's
      // secondary `hosts`, unlike the moved-source predicate that judges
      // the same hosts.
      const edited = '// ==MangaStashSource==\n'
          '// {"id": "asura-scans", "name": "Asura Scans", '
          '"baseUrl": "https://asurascans.com", "version": 2, '
          '"contract": 1, "hosts": '
          '["old.asurascans.com", "cdn.asurascans.com"]}\n'
          '// ==/MangaStashSource==\n'
          '// shipped\n';
      assetMap['packages/domain_manga/assets/sources/asura-scans.js'] = edited;
      final registry = await create();

      expect(registry.fromHost('asurascans.com')?.name, 'Asura Scans');
      // www.-prefixed hosts strip to the bare name.
      expect(registry.fromHost('www.asurascans.com')?.name, 'Asura Scans');
      // Secondary script-header hosts resolve too.
      expect(registry.fromHost('old.asurascans.com')?.name, 'Asura Scans');
      expect(registry.fromHost('cdn.asurascans.com')?.name, 'Asura Scans');
      expect(registry.fromHost('www.cdn.asurascans.com')?.name, 'Asura Scans');
      // Case-insensitive on both sides.
      expect(registry.fromHost('ASURASCANS.COM')?.name, 'Asura Scans');
      expect(registry.fromHost('unknown.com'), isNull);
    });

    test('values are fresh before entries emits', () async {
      final registry = await create();
      final seen = <String?>[];
      final sub = registry.entries.listen((_) {
        final asura = registry.fromName('Asura Scans') as ScriptSourceExternal?;
        seen.add(asura?.script.code);
      });
      await pumpEventQueue();

      final edited = script(
        id: 'asura-scans',
        name: 'Asura Scans',
        body: '//e',
      );
      await registry.save(edited);
      await pumpEventQueue();

      expect(seen.last, edited);
      await sub.cancel();
    });

    test(
      'bundled manhua-plus.js parses at v7 and resolves cdn.manhuaplus.com',
      () async {
        final bundledCode = File(
          'assets/sources/manhua-plus.js',
        ).readAsStringSync();
        const key = 'packages/domain_manga/assets/sources/manhua-plus.js';

        // Simulate a user edit saved while the shipped script was at v6.
        final v6Code = bundledCode.replaceFirst('"version": 7,', '"version": 6,');
        assetMap[key] = v6Code;
        final previous = await create();
        await previous.save(v6Code);

        // Reload with the bundled v7 asset and confirm updateAvailable.
        assetMap[key] = bundledCode;
        final registry = await create();
        final entry = registry.entries.value.firstWhere(
          (e) => e.script.id == 'manhua-plus',
        );
        expect(entry.shipped?.version, 7);
        expect(entry.shipped?.hosts, [
          'manhuaplus.com',
          'cdn.mhpcdn.com',
          'cdn.manhuaplus.com',
        ]);
        expect(entry.shipped?.timeouts, {'chapters': 60000, 'images': 30000});
        expect(entry.status, SourceStatus.updateAvailable);

        // Reset to bundled v7 and verify all host consumers.
        await registry.reset('manhua-plus');
        Sources.bind(registry);
        addTearDown(() => Sources.unbind(registry));

        for (final host in [
          'manhuaplus.com',
          'cdn.mhpcdn.com',
          'cdn.manhuaplus.com',
          'CDN.MANHUAPLUS.COM',
        ]) {
          expect(registry.fromHost(host)?.name, 'Manhua Plus', reason: host);
          expect(Sources.fromHost(host)?.name, 'Manhua Plus', reason: host);
        }

        final source = registry.fromName('Manhua Plus')!;
        expect(
          source.movedHostOf('https://cdn.manhuaplus.com/2026/12/19/page.jpg'),
          isNull,
        );
      },
    );

    test('the shipped scripts declare their filters', () {
      const expected = {
        'manga-katana': SourceFilters(
          orders: {
            SearchOrders.updatedAt,
            SearchOrders.latestUploadedChapter,
            SearchOrders.createdAt,
            SearchOrders.title,
          },
          status: {
            MangaStatus.ongoing,
            MangaStatus.completed,
            MangaStatus.cancelled,
          },
          genres: SourceGenreChoice.many,
          genreModes: true,
          excludeGenres: true,
        ),
        'manhua-plus': SourceFilters(
          orders: {
            SearchOrders.updatedAt,
            SearchOrders.latestUploadedChapter,
            SearchOrders.createdAt,
            SearchOrders.title,
            SearchOrders.rating,
            SearchOrders.followedCount,
          },
          genres: SourceGenreChoice.one,
        ),
        'asura-scans': SourceFilters(
          orders: {
            SearchOrders.title,
            SearchOrders.relevance,
            SearchOrders.rating,
          },
          bothDirections: true,
          status: {
            MangaStatus.ongoing,
            MangaStatus.completed,
            MangaStatus.hiatus,
            MangaStatus.cancelled,
          },
          genres: SourceGenreChoice.many,
          withTitle: true,
        ),
        'weeb-central': SourceFilters(
          orders: {
            SearchOrders.title,
            SearchOrders.relevance,
            SearchOrders.followedCount,
            SearchOrders.createdAt,
            SearchOrders.latestUploadedChapter,
            SearchOrders.rating,
          },
          bothDirections: true,
          status: {
            MangaStatus.ongoing,
            MangaStatus.completed,
            MangaStatus.hiatus,
            MangaStatus.cancelled,
          },
          genres: SourceGenreChoice.many,
          withTitle: true,
        ),
      };
      expect(expected.keys, unorderedEquals(shippedSourceIds));

      for (final MapEntry(key: id, value: filters) in expected.entries) {
        final code = File('assets/sources/$id.js').readAsStringSync();
        expect(SourceScript.parse(code).filters, filters, reason: id);
      }
    });
  });
}
