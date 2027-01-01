// Tests for GetMangaUseCase on scraped sources (issue #114): a detail
// parse that extracts no title must fail as a parse error at scrape time
// instead of syncing a null-title manga into the DB that later surfaces
// as a DataNotFoundException. The source is a mocked SourceExternal
// returning an untitled MangaScrapped (issue #115); the failed validation
// must also evict the runner's cached script result.
//
// Run with: fvm flutter test test/use_case/manga/get_manga_use_case_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/use_case/manga/get_manga_use_case.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:mocktail/mocktail.dart';

import '../../mock/mock_sources.dart';

class MockMangaService extends Mock implements MangaService {}


class MockMangaDao extends Mock implements MangaDao {}

class MockLogBox extends Mock implements LogBox {}

const _mangaId = 'm-1';
// The stored webUrl must live on the mocked source's own host (issue #206):
// a URL on any other host now counts as "moved" and would freeze the manga.
const _mangaUrl = 'https://scraped.example.com/manga/one-piece.49';

void main() {
  late MockMangaDao mangaDao;
  late MockMangaService mangaService;
  late MockRunSourceScriptUseCase runner;
  late MockSourceExternal source;
  late MockSourceRegistry registry;
  late GetMangaUseCase useCase;

  setUpAll(() {
    registerFallbackValue(const <MangaTablesCompanion, List<String>>{});
  });

  setUp(() {
    mangaDao = MockMangaDao();
    mangaService = MockMangaService();
    runner = mockRunner();
    source = mockScrapedSource(name: 'Manga Katana');
    registry = mockRegistry([source]);
    final logBox = MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );
    useCase = GetMangaUseCase(
      runner: runner,
      registry: registry,
      mangaService: mangaService,
      mangaDao: mangaDao,
      logBox: logBox,
    );

    // The DB row carries a webUrl but no title — propertiesFilled is
    // false, so execute() rescrapes the detail page.
    when(() => mangaDao.search(ids: any(named: 'ids'))).thenAnswer(
      (_) async => [
        MangaModel(
          manga: MangaDrift(
            id: _mangaId,
            webUrl: _mangaUrl,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
      ],
    );
    when(
      () => mangaDao.adds(
        values: any(named: 'values'),
        tagsComplete: any(named: 'tagsComplete'),
      ),
    ).thenAnswer((_) async => []);
  });

  test(
    'a detail parse without a title fails as a parse error instead of syncing garbage (#114)',
    () async {
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => const MangaScrapped());

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect(result, isA<Error<Manga>>());
      final error = (result as Error<Manga>).error;
      expect(error, isA<FailedParsingHtmlException>());
      expect((error as FailedParsingHtmlException).url, _mangaUrl);
      expect(error.source, 'Manga Katana');
      expect(error.parser, 'manga');
      expect(error.missingFields, ['title']);
      // The null-title manga never reaches the DB sync, and the cached
      // script result behind it is dropped.
      verifyNever(
        () => mangaDao.adds(
          values: any(named: 'values'),
          tagsComplete: any(named: 'tagsComplete'),
        ),
      );
      verify(() => runner.evict(url: _mangaUrl)).called(1);
    },
  );

  // The DAO then removes the genres that the page no longer has (#327).
  test('the detail page gives the complete genre list', () async {
    when(
      () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).thenAnswer(
      (_) async => const MangaScrapped(title: 'One Piece', tags: ['Action']),
    );

    await useCase.execute(source: source, mangaId: _mangaId);

    verify(
      () => mangaDao.adds(values: any(named: 'values'), tagsComplete: true),
    ).called(1);
  });

  test('runs the code saved after the screen captured its source', () async {
    // The detail screen resolved `source` before the user saved a fix; the
    // registry now holds an adapter with the new code under the same name.
    final edited = mockScrapedSource(name: 'Manga Katana');
    when(() => registry.fromName('Manga Katana')).thenReturn(edited);
    when(
      () => edited.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).thenAnswer((_) async => const MangaScrapped());

    await useCase.execute(source: source, mangaId: _mangaId, useCache: false);

    verify(
      () => edited.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).called(1);
    verifyNever(
      () => source.manga(url: any(named: 'url'), useCache: any(named: 'useCache')),
    );
  });

  test('falls back to the passed source when the registry lost it', () async {
    when(() => registry.fromName('Manga Katana')).thenReturn(null);
    when(
      () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).thenAnswer((_) async => const MangaScrapped());

    await useCase.execute(source: source, mangaId: _mangaId, useCache: false);

    verify(
      () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).called(1);
  });

  // Issue #195: a saved 1x1 placeholder made the manga look complete, so its
  // detail page was never read again and the blank cover stayed.
  group('saved placeholder cover', () {
    setUp(() {
      when(() => mangaDao.search(ids: any(named: 'ids'))).thenAnswer(
        (_) async => [
          MangaModel(
            manga: MangaDrift(
              id: _mangaId,
              title: 'One Piece',
              author: 'Oda',
              description: 'Pirates',
              coverUrl: 'data:image/gif;base64,R0lGOD',
              webUrl: _mangaUrl,
              source: 'Manga Katana',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
            tags: [
              TagDrift(
                id: 1,
                name: 'Action',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ],
          ),
        ],
      );
    });

    test('reads the detail page again and saves the real cover', () async {
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer(
        (_) async => const MangaScrapped(
          title: 'One Piece',
          coverUrl: 'https://scraped.example.com/cover.jpg',
        ),
      );

      await useCase.execute(source: source, mangaId: _mangaId);

      final saved =
          verify(
                () => mangaDao.adds(
                  values: captureAny(named: 'values'),
                  tagsComplete: any(named: 'tagsComplete'),
                ),
              ).captured.single
              as Map<MangaTablesCompanion, List<String>>;
      expect(
        saved.keys.single.coverUrl.value,
        'https://scraped.example.com/cover.jpg',
      );
    });

    test('gives an error, not a crash, when the page does not load', () async {
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => throw Exception('offline'));

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect(result, isA<Error<Manga>>());
    });
  });

  // Issue #358: a stored title without an author or genres gave an error
  // without a connection, although its downloaded chapters can be read.
  group('stored title without all details', () {
    const offline = SourceScriptException(
      function: 'manga',
      message: 'offline',
      loadFailed: true,
    );

    test('gives the stored title when the connection fails', () async {
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => throw offline);

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect(result, isA<Success<Manga>>());
      expect((result as Success<Manga>).data.id, _mangaId);
      // It still asks the site first, so the details are added later.
      verify(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).called(1);
    });

    test('gives the stored Manga Dex title when the connection fails',
        () async {
      when(() => source.builtIn).thenReturn(true);
      when(
        () => mangaService.detail(
          id: any(named: 'id'),
          includes: any(named: 'includes'),
        ),
      ).thenAnswer(
        (_) async => throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: 'offline',
        ),
      );

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect((result as Success<Manga>).data.id, _mangaId);
    });

    test('a refresh gives the error when the connection fails', () async {
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => throw offline);

      final result = await useCase.execute(
        source: source,
        mangaId: _mangaId,
        useCache: false,
      );

      expect((result as Error<Manga>).error, offline);
    });

    test('gives the error of a script fault', () async {
      const fault = SourceScriptException(function: 'manga', message: 'boom');
      when(
        () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => throw fault);

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect((result as Error<Manga>).error, fault);
    });

    test('gives the error when no title is stored', () async {
      when(() => source.builtIn).thenReturn(true);
      when(
        () => mangaDao.search(ids: any(named: 'ids')),
      ).thenAnswer((_) async => []);
      when(
        () => mangaService.detail(
          id: any(named: 'id'),
          includes: any(named: 'includes'),
        ),
      ).thenAnswer(
        (_) async => throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: 'offline',
        ),
      );

      final result = await useCase.execute(source: source, mangaId: _mangaId);

      expect((result as Error<Manga>).error, isA<NetworkException>());
    });
  });

  // Issue #206: a manga whose stored webUrl lives on a host the source no
  // longer serves is frozen — only stored data is served and nothing scrapes.
  group('moved source', () {
    late MockSourceExternal newSource;

    setUp(() {
      // The user edited the script: the source now serves another domain,
      // while the stored manga still points at the dead old host.
      newSource = mockScrapedSource(
        name: 'Manga Katana',
        baseUrl: 'https://new.example',
      );
      when(() => registry.fromName('Manga Katana')).thenReturn(newSource);
      when(() => mangaDao.search(ids: any(named: 'ids'))).thenAnswer(
        (_) async => [
          MangaModel(
            manga: MangaDrift(
              id: _mangaId,
              webUrl: 'https://old.example/t',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ),
        ],
      );
    });

    test(
      'returns the stored manga even with useCache: false and unfilled properties',
      () async {
        final result = await useCase.execute(
          source: source,
          mangaId: _mangaId,
          useCache: false,
        );

        expect(result, isA<Success<Manga>>());
        expect((result as Success<Manga>).data.webUrl, 'https://old.example/t');
        verifyNever(
          () => newSource.manga(
            url: any(named: 'url'),
            useCache: any(named: 'useCache'),
          ),
        );
      },
    );

    test('no stored row keeps the existing not-found path', () async {
      // Nothing stored ⇒ no stored webUrl ⇒ never moved; the unreachable
      // "nothing stored → SourceMovedException" row of the spec stays out.
      when(
        () => mangaDao.search(ids: any(named: 'ids')),
      ).thenAnswer((_) async => []);

      final result = await useCase.execute(
        source: source,
        mangaId: _mangaId,
        useCache: false,
      );

      expect(result, isA<Error<Manga>>());
      expect((result as Error<Manga>).error, isA<DataNotFoundException>());
    });

    test('unresolved source falls back to the passed source', () async {
      // A deleted script (fromName → null) behaves exactly as before the
      // feature: the passed source serves the stored host, so it scrapes.
      final passedSource = mockScrapedSource(
        name: 'Manga Katana',
        baseUrl: 'https://old.example',
      );
      when(() => registry.fromName('Manga Katana')).thenReturn(null);
      when(
        () => passedSource.manga(
          url: 'https://old.example/t',
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async => const MangaScrapped());

      await useCase.execute(
        source: passedSource,
        mangaId: _mangaId,
        useCache: false,
      );

      verify(
        () => passedSource.manga(
          url: 'https://old.example/t',
          useCache: any(named: 'useCache'),
        ),
      ).called(1);
    });
  });
}
