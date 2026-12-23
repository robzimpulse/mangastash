// Tests for LibraryFailure.message (issue #286): the text a screen shows when
// a library change fails.
//
// Run with: fvm flutter test test/src/util/library_failure_test.dart
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_browse/src/util/library_failure.dart';

import '../../mock/mock.dart';

void main() {
  setUp(() {
    bindSources([FakeScrapedSourceExternal(name: 'Asura Scans')]);
  });

  String message({required bool isRemoving, required Exception error}) {
    return LibraryFailure(isRemoving: isRemoving, error: error).message;
  }

  test('a failed add', () {
    expect(
      message(isRemoving: false, error: Exception('write')),
      'Could not add to library',
    );
  });

  test('a failed remove', () {
    expect(
      message(isRemoving: true, error: Exception('write')),
      'Could not remove from library',
    );
  });

  test('a disabled source asks to turn it on', () {
    const error = SourceDisabledException(sourceName: 'Asura Scans');

    for (final isRemoving in [false, true]) {
      expect(
        message(isRemoving: isRemoving, error: error),
        'Turn on Asura Scans to change this title',
      );
    }
  });

  test('a source that no longer exists has nothing to turn on', () {
    const error = SourceDisabledException(sourceName: 'Gone Scans');

    expect(
      message(isRemoving: false, error: error),
      'Could not add to library',
    );
    expect(
      message(isRemoving: true, error: error),
      'Could not remove from library',
    );
  });
}
