import 'package:dio/dio.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
// flutter_cache_manager does not export its mime converter.
// ignore: implementation_imports
import 'package:flutter_cache_manager/src/web/mime_converter.dart';

import 'mime_type_of.dart';

class DioGetResponse implements FileServiceResponse {
  final DateTime _receivedTime = DateTime.now();
  final Response<ResponseBody> _response;

  DioGetResponse(this._response);

  /// The response body; it can be listened to once.
  @override
  Stream<List<int>> get content {
    return _response.data?.stream ?? const Stream.empty();
  }

  @override
  int? get contentLength {
    final length = _response.headers[Headers.contentLengthHeader]?.firstOrNull;
    if (length == null) return null;
    return int.tryParse(length);
  }

  @override
  String? get eTag => _response.headers['etag']?.firstOrNull;

  @override
  String get fileExtension {
    final header = _response.headers[Headers.contentTypeHeader]?.firstOrNull;
    return mimeTypes[mimeTypeOf(header)] ?? '';
  }

  @override
  int get statusCode => _response.statusCode ?? -1;

  @override
  DateTime get validTill {
    // Without a cache-control header we keep the file for a week
    var ageDuration = const Duration(days: 7);
    final controlHeader = _response.headers['cache-control']?.firstOrNull;
    if (controlHeader != null) {
      final controlSettings = controlHeader.split(',');
      for (final setting in controlSettings) {
        final sanitizedSetting = setting.trim().toLowerCase();
        if (sanitizedSetting == 'no-cache') {
          ageDuration = const Duration();
        }
        if (sanitizedSetting.startsWith('max-age=')) {
          var validSeconds = int.tryParse(sanitizedSetting.split('=')[1]) ?? 0;
          if (validSeconds > 0) {
            ageDuration = Duration(seconds: validSeconds);
          }
        }
      }
    }

    return _receivedTime.add(ageDuration);
  }
}
