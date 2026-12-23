// Tests for Chapter.from's MangaDex mapping (issue #267): the chapter keeps its
// language, which selects the flag in the chapter list.
//
// Run with: fvm flutter test test/src/chapter_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

void main() {
  test('a MangaDex chapter keeps its language', () {
    final chapter = Chapter.from(
      data: ChapterData.fromJson(<String, dynamic>{
        'id': 'c1',
        'type': 'chapter',
        'relationships': <dynamic>[],
        'attributes': <String, dynamic>{'translatedLanguage': 'pt-br'},
      }),
    );

    expect(chapter.translatedLanguage, 'pt-br');
  });
}
