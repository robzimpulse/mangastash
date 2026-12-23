import 'dart:convert';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class ImageBase64GetResponse implements FileServiceResponse {
  @override
  late final Stream<List<int>> content;

  @override
  late final String fileExtension;

  @override
  late final int? contentLength;

  @override
  late final String? eTag;

  @override
  late final int statusCode;

  @override
  late final DateTime validTill;

  ImageBase64GetResponse({required String imageBase64}) {
    final values = imageBase64.split(RegExp(r'[:;,]+'));

    // `data`, mime type, [parameters], data.
    if (values.length < 3) {
      throw ArgumentError('Invalid Base64 Data Url');
    }

    final ext = values[1].split('/').last;
    final data = values.last;

    if (data.isEmpty) {
      throw ArgumentError('Empty Base64 Data');
    }

    final imageByte = base64.decode(data);

    final imgExt = ['jpeg', 'jpg', 'gif', 'webp', 'png', 'ico', 'bmp', 'wbmp'];

    if (!imgExt.contains(ext.toLowerCase())) {
      throw ArgumentError('Unsupported Base64 Extension [$ext]');
    }

    content = Stream.value(imageByte);
    fileExtension = '.$ext';
    contentLength = imageByte.length;
    eTag = null;
    statusCode = 200;
    validTill = DateTime.now().add(const Duration(days: 7));
  }
}
