// Tests for GetMangaFromUrlUseCase. Scraped sources (issue #114): a
// detail parse that extracts no title must fail as a parse error at
// scrape time instead of syncing a null-title manga into the DB. The source
// is a mocked SourceExternal (issue #115); the failed validation must also
// evict the runner's cached script result. MangaDex links (issue #267) go to
// GetMangaUseCase with the id from the link.
//
// Run with: fvm flutter test test/use_case/manga/get_manga_from_url_use_case_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/sources/manga_dex_source_external.dart';
import 'package:domain_manga/src/use_case/manga/get_manga_from_url_use_case.dart';
import 'package:domain_manga/src/use_case/manga/get_manga_use_case.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../mock/mock_sources.dart';


class MockMangaDao extends Mock implements MangaDao {}

class MockLogBox extends Mock implements LogBox {}

class MockGetMangaUseCase extends Mock implements GetMangaUseCase {}

const _mangaUrl = 'https://mangakatana.com/manga/one-piece.49';

void main() {
  late MockMangaDao mangaDao;
  late MockRunSourceScriptUseCase runner;
  late MockSourceExternal source;
  late MockSourceRegistry registry;
  late MockGetMangaUseCase getMangaUseCase;
  late GetMangaFromUrlUseCase useCase;

  setUpAll(() {
    registerFallbackValue(const <MangaTablesCompanion, List<String>>{});
    registerFallbackValue(MangaDexSourceExternal());
  });

  setUp(() {
    mangaDao = MockMangaDao();
    runner = mockRunner();
    source = mockScrapedSource(name: 'Manga Katana');
    registry = mockRegistry([source]);
    getMangaUseCase = MockGetMangaUseCase();
    final logBox = MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );
    useCase = GetMangaFromUrlUseCase(
      runner: runner,
      registry: registry,
      mangaDao: mangaDao,
      logBox: logBox,
      getMangaUseCase: getMangaUseCase,
    );

    when(
      () => mangaDao.search(webUrls: any(named: 'webUrls')),
    ).thenAnswer((_) async => []);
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

      final result = await useCase.execute(source: source, url: _mangaUrl);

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

    await useCase.execute(source: source, url: _mangaUrl);

    verify(
      () => mangaDao.adds(values: any(named: 'values'), tagsComplete: true),
    ).called(1);
  });

  test('runs the code saved after the caller captured its source', () async {
    final edited = mockScrapedSource(name: 'Manga Katana');
    when(() => registry.fromName('Manga Katana')).thenReturn(edited);
    when(
      () => edited.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).thenAnswer((_) async => const MangaScrapped());

    await useCase.execute(source: source, url: _mangaUrl, useCache: false);

    verify(
      () => edited.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).called(1);
    verifyNever(
      () => source.manga(url: any(named: 'url'), useCache: any(named: 'useCache')),
    );
  });

  test('freezes a stored manga on a host the source no longer serves (#220)', () async {
    // GetMangaUseCase applies the moved-host freeze gate; this use case was
    // missed when the gate was added, so a paste of the moved URL scraped a
    // new-domain result and attached it to the frozen row.
    const movedUrl = 'https://moved.example.com/manga/one-piece.49';
    final stored = MangaModel(
      manga: MangaDrift(
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        id: 'm-1',
        title: 'One Piece',
        coverUrl: 'https://moved.example.com/cover.jpg',
        author: 'Author',
        artist: 'Artist',
        status: 'ongoing',
        description: 'Description',
        webUrl: movedUrl,
        source: 'Manga Katana',
      ),
    );
    when(
      () => mangaDao.search(webUrls: any(named: 'webUrls')),
    ).thenAnswer((_) async => [stored]);

    final result = await useCase.execute(
      source: source,
      url: movedUrl,
      useCache: false,
    );

    final manga = (result as Success<Manga>).data;
    expect(manga.id, 'm-1');
    expect(manga.webUrl, movedUrl);
    verifyNever(
      () => source.manga(url: any(named: 'url'), useCache: any(named: 'useCache')),
    );
    verifyNever(
      () => mangaDao.adds(
        values: any(named: 'values'),
        tagsComplete: any(named: 'tagsComplete'),
      ),
    );
  });

  test('forwards useCache to the scrape (#220)', () async {
    when(
      () => source.manga(url: _mangaUrl, useCache: any(named: 'useCache')),
    ).thenAnswer((_) async => const MangaScrapped());

    await useCase.execute(source: source, url: _mangaUrl, useCache: false);

    verify(() => source.manga(url: _mangaUrl, useCache: false)).called(1);
    verifyNever(() => source.manga(url: _mangaUrl, useCache: true));
  });

  // Issue #358: the same rule as in GetMangaUseCase.
  group('stored title without all details', () {
    // The stored address must be on the host of the mocked source (#206).
    const url = 'https://scraped.example.com/manga/one-piece.49';
    const offline = SourceScriptException(
      function: 'manga',
      message: 'offline',
      loadFailed: true,
    );

    void store(List<MangaModel> rows) {
      when(
        () => mangaDao.search(webUrls: any(named: 'webUrls')),
      ).thenAnswer((_) async => rows);
    }

    void fail(Object error) {
      when(
        () => source.manga(url: url, useCache: any(named: 'useCache')),
      ).thenAnswer((_) async => throw error);
    }

    setUp(() {
      store([
        MangaModel(
          manga: MangaDrift(
            id: 'm-1',
            title: 'One Piece',
            webUrl: url,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
      ]);
    });

    test('gives the stored title when the connection fails', () async {
      fail(offline);

      final result = await useCase.execute(source: source, url: url);

      expect(result, isA<Success<Manga>>());
      expect((result as Success<Manga>).data.id, 'm-1');
      verify(
        () => source.manga(url: url, useCache: any(named: 'useCache')),
      ).called(1);
    });

    test('a refresh gives the error when the connection fails', () async {
      fail(offline);

      final result = await useCase.execute(
        source: source,
        url: url,
        useCache: false,
      );

      expect((result as Error<Manga>).error, offline);
    });

    test('gives the error of a script fault', () async {
      const fault = SourceScriptException(function: 'manga', message: 'boom');
      fail(fault);

      final result = await useCase.execute(source: source, url: url);

      expect((result as Error<Manga>).error, fault);
    });

    test('gives the error when no title is stored', () async {
      store([]);
      fail(offline);

      final result = await useCase.execute(source: source, url: url);

      expect((result as Error<Manga>).error, offline);
    });
  });

  group('MangaDex links (#267)', () {
    const id = 'a1c7c817-4e59-43b7-9365-09675a149a6f';

    test('a MangaDex url loads the manga by its id', () async {
      const manga = Manga(id: id, title: 'One Piece');
      when(
        () => getMangaUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          useCache: any(named: 'useCache'),
        ),
      ).thenAnswer((_) async => Success(manga));

      for (final url in [
        'https://mangadex.org/title/$id',
        'https://mangadex.org/title/$id/some-name',
        'https://mangadex.org/title/$id/some-name?tab=art',
        'https://www.mangadex.org/title/$id',
      ]) {
        final result = await useCase.execute(
          source: MangaDexSourceExternal(),
          url: url,
          useCache: false,
        );

        expect(result, isA<Success<Manga>>(), reason: url);
        expect((result as Success<Manga>).data, manga, reason: url);
        verify(
          () => getMangaUseCase.execute(
            source: any(
              named: 'source',
              that: isA<MangaDexSourceExternal>(),
            ),
            mangaId: id,
            useCache: false,
          ),
        ).called(1);
      }
    });

    test('a MangaDex url without an id is an error', () async {
      for (final url in [
        'https://mangadex.org/titles/latest',
        'https://mangadex.org/title/not-an-id',
        'https://mangadex.org/title',
      ]) {
        final result = await useCase.execute(
          source: MangaDexSourceExternal(),
          url: url,
        );

        expect(result, isA<Error<Manga>>(), reason: url);
        expect(
          (result as Error<Manga>).error.toString(),
          contains('not a MangaDex manga link'),
          reason: url,
        );
      }
      verifyNever(
        () => getMangaUseCase.execute(
          source: any(named: 'source'),
          mangaId: any(named: 'mangaId'),
          useCache: any(named: 'useCache'),
        ),
      );
    });
  });
}
