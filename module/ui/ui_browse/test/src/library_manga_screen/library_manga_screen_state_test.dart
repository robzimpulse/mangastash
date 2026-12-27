// Tests for LibraryMangaScreenState.filteredMangas (issue #221): the query
// must lowercase both sides — the old code lowercased the manga titles but
// compared against the raw query, so any uppercase character in a query
// matched nothing.
//
// Run: fvm flutter test test/src/library_manga_screen/library_manga_screen_state_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_browse/src/library_manga_screen/library_manga_screen_state.dart';

void main() {
  const mangas = [
    Manga(id: '1', title: 'Solo Leveling'),
    Manga(id: '2', title: 'berserk'),
  ];

  test('an uppercase query matches case-insensitively (#221)', () {
    const state = LibraryMangaScreenState(
      isSearchActive: true,
      mangaTitle: 'SOLO',
      mangas: mangas,
    );

    expect(state.filteredMangas.map((manga) => manga.id), ['1']);
  });

  test('a lowercase query keeps matching (#221)', () {
    const state = LibraryMangaScreenState(
      isSearchActive: true,
      mangaTitle: 'solo',
      mangas: mangas,
    );

    expect(state.filteredMangas.map((manga) => manga.id), ['1']);
  });

  test('search inactive returns everything (#221)', () {
    const state = LibraryMangaScreenState(mangas: mangas);

    expect(state.filteredMangas, hasLength(2));
  });

  test('search and Downloaded Only both apply (#329)', () {
    const state = LibraryMangaScreenState(
      mangas: [
        ...mangas,
        Manga(id: '3', title: 'Solo Max'),
      ],
      isSearchActive: true,
      mangaTitle: 'solo',
      isDownloadedOnly: true,
      downloadedMangaIds: {'1', '2'},
    );

    expect(state.filteredMangas.map((manga) => manga.id), ['1']);
    expect(state.hasNoDownloads, isFalse);
  });

  test('Downloaded Only loads until the downloads are known (#329)', () {
    const loading = LibraryMangaScreenState(
      mangas: mangas,
      isDownloadedOnly: true,
    );
    const loaded = LibraryMangaScreenState(
      mangas: mangas,
      isDownloadedOnly: true,
      downloadedMangaIds: {},
    );

    expect(loading.isLoadingDownloads, isTrue);
    expect(loaded.isLoadingDownloads, isFalse);
    expect(loaded.hasNoDownloads, isTrue);
    expect(const LibraryMangaScreenState().isLoadingDownloads, isFalse);
  });
}
