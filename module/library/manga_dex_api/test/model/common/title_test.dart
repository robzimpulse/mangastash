// Tests for merging alternative titles (issue #266) and for texts in any
// language (issue #378).
//
// Run with: fvm flutter test test/model/common/title_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

void main() {
  test('filled keeps the romanized Chinese title', () {
    final title = [
      Title.fromJson({'zh': 'A'}),
      Title.fromJson({'zh-ro': 'B'}),
    ].filled;

    expect(title?.zh, 'A');
    expect(title?.zhRo, 'B');
  });

  // Issue #378: many titles have a name in their own language only.
  test('first is the first text that is not blank, in any language', () {
    expect(Title.fromJson({'pt-br': ' ', 'es': 'A', 'en': 'B'}).first, 'A');
    expect(Title.fromJson({'pt-br': ''}).first, null);
  });

  test('filled takes the first text of the main title', () {
    final title = [
      Title.fromJson({'pt-br': 'A'}),
      Title.fromJson({'es': 'B', 'en': 'C'}),
    ].filled;

    expect(title?.first, 'A');
    expect(title?.en, 'C');
  });
}
