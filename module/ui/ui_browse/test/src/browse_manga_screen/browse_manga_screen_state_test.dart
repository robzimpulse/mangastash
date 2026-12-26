// Tests for the source-filter rules of BrowseMangaScreenState (issue #325):
// which choices light up the Filter button and which sorts the source has.
//
// Run with: fvm flutter test test/src/browse_manga_screen/browse_manga_screen_state_test.dart
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:ui_browse/src/browse_manga_screen/browse_manga_screen_state.dart';

import '../../mock/mock.dart';

void main() {
  const filters = SourceFilters(
    orders: {SearchOrders.rating},
    status: {MangaStatus.ongoing},
    genres: SourceGenreChoice.many,
  );

  BrowseMangaScreenState state(
    SearchMangaParameter parameter, {
    SourceFilters? sourceFilters = filters,
  }) {
    return BrowseMangaScreenState(
      source: FakeScrapedSourceExternal(filters: sourceFilters),
      parameter: parameter,
    );
  }

  group('isFilterActive', () {
    test('is false for languages only', () {
      const parameter = SearchMangaParameter(
        originalLanguage: [LanguageCodes.english],
        availableTranslatedLanguage: [LanguageCodes.english],
      );

      expect(state(parameter).isFilterActive, isFalse);
      expect(state(parameter, sourceFilters: null).isFilterActive, isTrue);
    });

    test('is false for an unsupported status', () {
      const parameter = SearchMangaParameter(status: [MangaStatus.hiatus]);

      expect(state(parameter).isFilterActive, isFalse);
      expect(state(parameter, sourceFilters: null).isFilterActive, isTrue);
    });

    test('is true for a supported status or genre', () {
      expect(
        state(
          const SearchMangaParameter(status: [MangaStatus.ongoing]),
        ).isFilterActive,
        isTrue,
      );
      expect(
        state(
          const SearchMangaParameter(includedTags: ['a']),
        ).isFilterActive,
        isTrue,
      );
    });

    test('counts an excluded genre only with excludeGenres', () {
      const parameter = SearchMangaParameter(excludedTags: ['a']);

      expect(state(parameter).isFilterActive, isFalse);
      expect(
        state(
          parameter,
          sourceFilters: const SourceFilters(
            genres: SourceGenreChoice.many,
            excludeGenres: true,
          ),
        ).isFilterActive,
        isTrue,
      );
    });

    test('is false for a title search without withTitle', () {
      const parameter = SearchMangaParameter(
        title: 'solo',
        includedTags: ['a'],
      );

      expect(state(parameter).isFilterActive, isFalse);
      expect(
        state(
          parameter,
          sourceFilters: const SourceFilters(
            genres: SourceGenreChoice.many,
            withTitle: true,
          ),
        ).isFilterActive,
        isTrue,
      );
    });
  });

  test('supportsOrder follows the filters; without them all sorts', () {
    const parameter = SearchMangaParameter();

    expect(state(parameter).supportsOrder(SearchOrders.rating), isTrue);
    expect(state(parameter).supportsOrder(SearchOrders.updatedAt), isFalse);
    expect(
      state(parameter, sourceFilters: null).supportsOrder(
        SearchOrders.updatedAt,
      ),
      isTrue,
    );
  });
}
