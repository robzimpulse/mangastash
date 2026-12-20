// Tests for EmptyChapterException (#247): formatting and ensuring it is not
// treated as a SourceScriptException.loadFailed transient load error.
//
// Run with: fvm flutter test test/exception/empty_chapter_exception_test.dart
import 'package:core_network/core_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('toString includes url and optional source', () {
    const withoutSource = EmptyChapterException(
      'https://manhuaplus.com/manga/x/ch-1/',
    );
    const withSource = EmptyChapterException(
      'https://manhuaplus.com/manga/x/ch-1/',
      source: 'Manhua Plus',
    );

    expect(
      withoutSource.toString(),
      'EmptyChapterException : Chapter at https://manhuaplus.com/manga/x/ch-1/ has no images yet',
    );
    expect(
      withSource.toString(),
      'EmptyChapterException : Chapter at https://manhuaplus.com/manga/x/ch-1/ has no images yet (source Manhua Plus)',
    );
  });

  test('isTransientLoadError returns false for EmptyChapterException', () {
    const error = EmptyChapterException(
      'https://manhuaplus.com/manga/x/ch-1/',
      source: 'Manhua Plus',
    );

    expect(isTransientLoadError(error), isFalse);
  });
}
