/// Unit tests for [DioGetResponse] and [mimeTypeOf]: headers that are bad,
/// empty or missing never throw, and the body is passed through once
/// (issue #264).
///
/// Usage:
/// Run via `fvm flutter test test/manager/storage_manager/file_service/dio_get_response_test.dart`.
library;

import 'dart:typed_data';

import 'package:core_storage/src/manager/storage_manager/file_service/dio_get_response.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/mime_type_of.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioGetResponse _response({
  Map<String, List<String>> headers = const {},
  ResponseBody? body,
}) {
  return DioGetResponse(
    Response(
      requestOptions: RequestOptions(),
      headers: Headers.fromMap(headers),
      data: body,
      statusCode: 200,
    ),
  );
}

void main() {
  group('mimeTypeOf', () {
    test('is null for a header that cannot be parsed', () {
      expect(mimeTypeOf('image/jpeg; charset="x'), isNull);
    });

    test('is the lower-case mime type without parameters', () {
      expect(mimeTypeOf('Text/HTML; charset=utf-8'), 'text/html');
    });

    test('is null for a missing header', () {
      expect(mimeTypeOf(null), isNull);
    });
  });

  group('DioGetResponse', () {
    test('fileExtension follows the content type', () {
      final response = _response(
        headers: {
          'content-type': ['image/png'],
        },
      );

      expect(response.fileExtension, '.png');
    });

    test('fileExtension is empty for a bad content type', () {
      final response = _response(
        headers: {
          'content-type': ['image/jpeg; charset="x'],
        },
      );

      expect(response.fileExtension, '');
    });

    test('headers without a value count as missing', () {
      final response = _response(
        headers: {
          'etag': [],
          'content-length': [],
          'content-type': [],
          'cache-control': [],
        },
      );

      expect(response.eTag, isNull);
      expect(response.contentLength, isNull);
      expect(response.fileExtension, '');
      expect(response.validTill.isAfter(DateTime.now()), isTrue);
    });

    test('content gives the bytes once', () async {
      final response = _response(
        body: ResponseBody(
          Stream.fromIterable([
            Uint8List.fromList([1, 2]),
            Uint8List.fromList([3]),
          ]),
          200,
        ),
      );

      expect(await response.content.toList(), [
        [1, 2],
        [3],
      ]);
    });

    test('content is empty without a body', () async {
      expect(await _response().content.toList(), isEmpty);
    });
  });
}
