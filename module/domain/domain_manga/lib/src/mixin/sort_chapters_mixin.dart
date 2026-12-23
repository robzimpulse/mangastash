import 'package:collection/collection.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

mixin SortChaptersMixin {
  /// Returns [chapters] in the first order of [parameter]. Chapters without a
  /// usable value go last in both directions, and chapters with equal values
  /// keep their order.
  List<Chapter> sortChapters({
    required List<Chapter> chapters,
    required SearchChapterParameter parameter,
  }) {
    final option = parameter.orders?.keys.firstOrNull;
    final direction = parameter.orders?[option];
    if (direction == null) return chapters;

    final compare = switch (option) {
      ChapterOrders.readableAt => _comparator((e) => e.readableAt, direction),
      ChapterOrders.chapter => _comparator(
          (e) => double.tryParse(e.chapter ?? ''),
          direction,
        ),
      _ => null,
    };
    if (compare == null) return chapters;

    // `sorted` is not stable; mergeSort is.
    final result = [...chapters];
    mergeSort(result, compare: compare);
    return result;
  }

  Comparator<Chapter> _comparator(
    Comparable<Object>? Function(Chapter) valueOf,
    OrderDirections direction,
  ) {
    return (a, b) {
      final aValue = valueOf(a);
      final bValue = valueOf(b);
      if (aValue == null && bValue == null) return 0;
      if (aValue == null) return 1;
      if (bValue == null) return -1;
      return direction == OrderDirections.descending
          ? bValue.compareTo(aValue)
          : aValue.compareTo(bValue);
    };
  }
}
