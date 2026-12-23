// Tests for the MangaDex error text shown in logs (issue #266).
//
// Run with: fvm flutter test test/exception/server_exception_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';

void main() {
  test('toString shows status, title and detail', () {
    final text = MangadexServerException({
      'result': 'error',
      'errors': [
        {'status': 404, 'title': 'Not Found', 'detail': 'no manga'},
      ],
    }).toString();

    expect(text, contains('404'));
    expect(text, contains('Not Found'));
    expect(text, contains('no manga'));
  });

  test('toString without errors says unknown error', () {
    expect(
      MangadexServerException({'result': 'error', 'errors': []}).toString(),
      'MangadexServerException: unknown error',
    );
  });
}
