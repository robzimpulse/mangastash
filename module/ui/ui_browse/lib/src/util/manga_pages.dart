// Joins the pages of a manga list without listing a manga twice (issue #195).
//
// Usage: `[...state.mangas, ...state.mangas.newFrom(page)]`.
import 'package:entity_manga/entity_manga.dart';

/// Finds what a loaded page adds to the manga that are already listed.
extension MangaPages on List<Manga> {
  /// The manga of [page] that are not in this list, each one once. Two manga
  /// are the same when their ids are equal: a site can repeat a manga on every
  /// page, and its other fields change once its details were saved. A manga
  /// without an id is compared by all its fields.
  List<Manga> newFrom(List<Manga> page) {
    final seen = <Object>{for (final manga in this) manga.id ?? manga};
    return [
      for (final manga in page)
        if (seen.add(manga.id ?? manga)) manga,
    ];
  }
}
