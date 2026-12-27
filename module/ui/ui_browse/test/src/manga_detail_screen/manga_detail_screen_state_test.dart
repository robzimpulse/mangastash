// Tests for MangaDetailScreenState.filtered with the Downloaded filter: the
// chapters come from the database, not from the loaded page of the source
// (#329).
//
// Run with: fvm flutter test test/src/manga_detail_screen/manga_detail_screen_state_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_browse/src/manga_detail_screen/manga_detail_screen_state.dart';

void main() {
  const downloaded = [
    Chapter(id: 'c-2', chapter: '2'),
    Chapter(id: 'c-10', chapter: '10'),
    Chapter(id: 'c-1', chapter: '1'),
  ];

  List<String?> ids(MangaDetailScreenState state) {
    return [for (final chapter in state.filtered) chapter.id];
  }

  MangaDetailScreenState state({
    List<Chapter>? downloadedChapters = downloaded,
    ChapterConfig config = const ChapterConfig(downloaded: true, unread: false),
    Map<String, Chapter> histories = const {},
  }) {
    return MangaDetailScreenState(
      chapters: const [
        Chapter(id: 'c-1', chapter: '1'),
        Chapter(id: 'c-3', chapter: '3'),
      ],
      downloadedChapters: downloadedChapters,
      config: config,
      histories: histories,
    );
  }

  test('the Downloaded filter lists stored chapters in the chosen order', () {
    ChapterConfig sorted(ChapterSortOrderEnum order) {
      return ChapterConfig(downloaded: true, unread: false, sortOrder: order);
    }

    // No `chapterParameter`: it has no order before the title details answer.
    expect(ids(state(config: sorted(ChapterSortOrderEnum.asc))), [
      'c-1',
      'c-2',
      'c-10',
    ]);
    expect(ids(state(config: sorted(ChapterSortOrderEnum.desc))), [
      'c-10',
      'c-2',
      'c-1',
    ]);
  });

  test('Downloaded and Unread both apply', () {
    final result = state(
      config: const ChapterConfig(downloaded: true, unread: true),
      histories: {'c-2': Chapter(id: 'c-2', lastReadAt: DateTime.utc(2026))},
    );

    expect(ids(result), ['c-10', 'c-1']);
  });

  test('without the filter the chapters of the source show', () {
    final result = state(
      config: const ChapterConfig(downloaded: false, unread: false),
    );

    expect(ids(result), ['c-1', 'c-3']);
    expect(result.downloadedChapterIds, {'c-1', 'c-2', 'c-10'});
  });

  test('chapters that are not loaded give an empty list', () {
    expect(ids(state(downloadedChapters: null)), isEmpty);
  });
}
