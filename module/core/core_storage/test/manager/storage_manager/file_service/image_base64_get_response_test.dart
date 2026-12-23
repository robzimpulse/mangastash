/// Unit tests for [ImageBase64GetResponse]: a data url becomes the image
/// bytes, and a value without image data is rejected with an
/// [ArgumentError] (issue #264).
///
/// Usage:
/// Run via `fvm flutter test test/manager/storage_manager/file_service/image_base64_get_response_test.dart`.
library;

import 'package:core_storage/src/manager/storage_manager/file_service/image_base64_get_response.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decodes a data url', () async {
    final response = ImageBase64GetResponse(
      imageBase64: 'data:image/png;base64,AQID',
    );

    expect(await response.content.toList(), [
      [1, 2, 3],
    ]);
    expect(response.fileExtension, '.png');
    expect(response.contentLength, 3);
  });

  for (final value in ['', 'abc', 'data:image/png;base64,']) {
    test('rejects "$value"', () {
      expect(
        () => ImageBase64GetResponse(imageBase64: value),
        throwsArgumentError,
      );
    });
  }
}
