// Tests for merging alternative titles (issue #266).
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
}
