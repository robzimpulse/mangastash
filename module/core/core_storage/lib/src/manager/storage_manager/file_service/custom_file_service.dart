/// File service implementation for cache managers backed by Dio and headless webview fallback.
///
/// Fetches files using Dio stream responses, optionally rejecting `text/html` responses
/// (such as bot challenge or Cloudflare interstitials) when [rejectHtml] is true so that
/// the request falls back to [HeadlessWebviewUseCase.image] rather than caching HTML as images.
/// A MangaDex image has no fallback: its servers accept Dio's User-Agent, but on Android they
/// refuse the webview's browser one, so the error is thrown as a typed exception of
/// `mapDioError` (issue #205). The same holds for a site that gives no answer: the webview
/// would only wait for it once more (issue #332).
///
/// Usage:
/// Instantiate with Dio and HeadlessWebviewUseCase getters, optionally setting [rejectHtml] to true
/// for image caches:
/// `CustomFileService(dio: () => locator(), headlessWebviewUseCase: () => locator(), rejectHtml: true);`
library;

import 'package:core_network/core_network.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:universal_io/io.dart';

import 'dio_get_response.dart';
import 'image_base64_get_response.dart';
import 'mime_type_of.dart';

class CustomFileService extends FileService {
  final ValueGetter<Dio> _dio;
  final ValueGetter<HeadlessWebviewUseCase> _headlessWebviewUseCase;
  final bool _rejectHtml;

  CustomFileService({
    required this._dio,
    required this._headlessWebviewUseCase,
    this._rejectHtml = false,
  }) {
    // Also counts the files that wait in the `RequestQueue`, which sets the
    // real limits. With the default of 10, the waiting files of one source
    // hold back all others.
    concurrentFetches = 50;
  }

  /// A copy of this service that rejects `text/html` bodies (falling back to
  /// the headless webview), or this service itself when it already does.
  /// `ImagesCacheManager` applies it to whatever service it is given, so the
  /// image cache can never store an HTML page as an image (issue #207).
  CustomFileService withRejectHtml() {
    if (_rejectHtml) return this;
    return CustomFileService(
      dio: _dio,
      headlessWebviewUseCase: _headlessWebviewUseCase,
      rejectHtml: true,
    );
  }

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      return await _getUsingDio(url, headers: headers);
    } catch (error) {
      // On Android the webview is refused, and its error hides this one.
      if (MangaDexEdgeInterceptor.isEdgeHost(Uri.parse(url).host)) {
        throw mapDioError(error);
      }
      if (error is DioException &&
          error.type == DioExceptionType.connectionTimeout) {
        throw mapDioError(error);
      }
      return _getUsingBrowser(url, headers: headers);
    }
  }

  Future<FileServiceResponse> _getUsingDio(
    String url, {
    Map<String, String>? headers,
  }) async {
    final response = await _dio().get<ResponseBody>(
      url,
      options: Options(
        headers: headers ?? {},
        responseType: ResponseType.stream,
      ),
    );

    if (_rejectHtml) {
      final headersMap = response.data?.headers;
      String? contentTypeHeader;
      if (headersMap != null) {
        for (final entry in headersMap.entries) {
          if (entry.key.toLowerCase() == 'content-type') {
            contentTypeHeader = entry.value.firstOrNull;
            break;
          }
        }
      }

      // An unparseable content type is not text/html.
      if (mimeTypeOf(contentTypeHeader) == 'text/html') {
        await response.data?.stream.listen((_) {}).cancel();
        throw HttpException(
          'HTML response rejected for image: $contentTypeHeader',
        );
      }
    }

    return DioGetResponse(response);
  }

  Future<FileServiceResponse> _getUsingBrowser(
    String url, {
    Map<String, String>? headers,
  }) async {
    return ImageBase64GetResponse(
      imageBase64: await _headlessWebviewUseCase().image(url, headers: headers),
    );
  }
}
