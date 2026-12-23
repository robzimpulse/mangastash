// Tests for SortChaptersMixin (issue #267): chapters without a usable value go
// last in both directions, and chapters with equal values keep their order.
//
// Run with: fvm flutter test test/mixin/sort_chapters_mixin_test.dart
import 'package:domain_manga/src/mixin/sort_chapters_mixin.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

class _Sorter with SortChaptersMixin {}

List<Chapter> _sort(
  List<Chapter> chapters,
  ChapterOrders order,
  OrderDirections direction,
) {
  return _Sorter().sortChapters(
    chapters: chapters,
    parameter: SearchChapterParameter(orders: {order: direction}),
  );
}

void main() {
  group('null dates go last in both directions', () {
    final chapters = [
      for (final day in [2, null, 1, null, 3])
        Chapter(readableAt: day == null ? null : DateTime(2026, 1, day)),
    ];

    for (final (direction, expected) in [
      (OrderDirections.ascending, [1, 2, 3, null, null]),
      (OrderDirections.descending, [3, 2, 1, null, null]),
    ]) {
      test(direction.name, () {
        final sorted = _sort(chapters, ChapterOrders.readableAt, direction);

        expect([for (final e in sorted) e.readableAt?.day], expected);
      });
    }
  });

  group('chapters without a number go last in both directions', () {
    final chapters = [
      for (final chapter in ['2', 'extra', '1']) Chapter(chapter: chapter),
    ];

    for (final (direction, expected) in [
      (OrderDirections.ascending, ['1', '2', 'extra']),
      (OrderDirections.descending, ['2', '1', 'extra']),
    ]) {
      test(direction.name, () {
        final sorted = _sort(chapters, ChapterOrders.chapter, direction);

        expect([for (final e in sorted) e.chapter], expected);
      });
    }
  });

  group('equal values keep their order', () {
    // More than 32 chapters: `sorted` switches from insertion sort (stable) to
    // quicksort (not stable) there.
    final many = [for (var i = 0; i < 100; i++) Chapter(id: '$i', chapter: '1')];

    for (final direction in OrderDirections.values) {
      test(direction.name, () {
        final pair = _sort(
          const [Chapter(id: 'a', chapter: '1'), Chapter(id: 'b', chapter: '1')],
          ChapterOrders.chapter,
          direction,
        );

        expect([for (final e in pair) e.id], ['a', 'b']);
        expect(_sort(many, ChapterOrders.chapter, direction), many);
      });
    }
  });
}
