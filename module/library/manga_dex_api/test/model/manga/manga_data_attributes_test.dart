// Tests for the incomplete attributes MangaDex can send (issue #266).
//
// Run with: fvm flutter test test/model/manga/manga_data_attributes_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

void main() {
  test('a list counts as an empty text', () {
    final attributes = MangaDataAttributes.fromJson({
      'title': <dynamic>[],
      'description': <dynamic>[],
    });

    expect(attributes.title, isNull);
    expect(attributes.description, isNull);
  });

  test('the reset flag defaults to false', () {
    expect(
      MangaDataAttributes.fromJson({}).chapterNumbersResetOnNewVolume,
      isFalse,
    );
    expect(
      MangaDataAttributes.fromJson({
        'chapterNumbersResetOnNewVolume': null,
      }).chapterNumbersResetOnNewVolume,
      isFalse,
    );
  });
}
