/// Safe parser for the `content-type` header of a file response.
///
/// Purpose: servers send broken content types, and `ContentType.parse` throws
/// for them; a file response must not fail because of its header.
/// Usage: `mimeTypeOf(headers['content-type']?.firstOrNull)`.
library;

import 'package:universal_io/io.dart';

/// The lower-case mime type of a `content-type` [header] without its
/// parameters, or null when the header is missing or cannot be parsed.
String? mimeTypeOf(String? header) {
  if (header == null) return null;
  try {
    return ContentType.parse(header).mimeType.toLowerCase();
  } on Exception {
    // HttpException or FormatException, depending on the platform.
    return null;
  }
}
