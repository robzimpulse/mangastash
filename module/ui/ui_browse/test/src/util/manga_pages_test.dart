// Tests for MangaPages.newFrom: which manga a new page adds (issue #195).
//
// Run with: fvm flutter test test/src/util/manga_pages_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_browse/src/util/manga_pages.dart';

void main() {
  test('a listed manga is not new, even when its details changed', () {
    const listed = [Manga(id: 'a'), Manga(id: 'b')];
    const page = [Manga(id: 'a', author: 'Author'), Manga(id: 'c')];

    expect(listed.newFrom(page), const [Manga(id: 'c')]);
  });

  test('a manga that is twice on one page is new once', () {
    const page = [Manga(id: 'a'), Manga(id: 'a', author: 'Author')];

    expect(const <Manga>[].newFrom(page), const [Manga(id: 'a')]);
  });

  test('manga without an id are compared by their fields', () {
    const listed = [Manga(title: 'A')];
    const page = [Manga(title: 'A'), Manga(title: 'B')];

    expect(listed.newFrom(page), const [Manga(title: 'B')]);
  });
}
