/// Factory for configuring and creating shared [Dio] HTTP client instances.
///
/// Sets timeouts, attaches [UserAgentManager], registers [MangaDexEdgeInterceptor]
/// to bypass MangaDex POWBlock challenges and detect challenge redirects, sends requests through
/// a [RequestQueue], validates URI paths, logs traffic, and configures smart retries.
///
/// Usage:
/// Call [DioManager.create] with a [LogBox] instance to get a configured [Dio] client.
library;

import 'package:core_analytics/core_analytics.dart';
import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';
import 'package:universal_io/io.dart';

import '../interceptor/dio_reject_interceptor.dart';
import '../interceptor/mangadex_edge_interceptor.dart';
import '../interceptor/referer_interceptor.dart';
import '../mixin/user_agent_mixin.dart';
import 'queued_http_client_adapter.dart';
import 'request_queue.dart';
import 'user_agent_manager.dart';

/// Requests to MangaDex hosts (`mangadex.org`, `mangadex.network` and their
/// subdomains) have their User-Agent stripped by [MangaDexEdgeInterceptor],
/// because MangaDex refuses a browser, and any redirected challenge page
/// response is rejected.
class DioManager {
  /// In dio 5.11.1, receiveTimeout bounds the wait for the response HEADERS
  /// (time-to-first-byte, `request.close()` in `io_adapter.dart`) and then
  /// each gap between body chunks. A server that takes >30s to first byte —
  /// or stalls >30s mid-body — fails with `DioException.receiveTimeout` and
  /// `CustomFileService` falls back to the heavyweight headless-webview path
  /// (not for MangaDex, issue #205).
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);

  /// A [RequestQueue] that writes each wait to [log].
  static RequestQueue createQueue({required LogBox log}) {
    return RequestQueue(
      onWait: (uri, until) {
        log.log('Delay request for $uri until $until', name: 'DioManager');
      },
    );
  }

  /// [requestQueue] is shared with the hidden browser; without it the client
  /// gets its own queue. [refererInterceptor] names the site of a source to its
  /// image servers; without it no request gets a `Referer`.
  static Dio create({required LogBox log, List<Duration> retryDelays = const [Duration(milliseconds: 500), Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 4)], UserAgentManager? userAgentManager, RequestQueue? requestQueue, RefererInterceptor? refererInterceptor}) {
    final dio = Dio(
      BaseOptions(
        headers: {HttpHeaders.userAgentHeader: userAgentManager?.current ?? UserAgentMixin.staticUserAgent},
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
      ),
    );

    dio.httpClientAdapter = QueuedHttpClientAdapter(
      dio.httpClientAdapter,
      requestQueue ?? createQueue(log: log),
    );

    final manager = userAgentManager;
    if (manager != null) {
      manager.attach(dio);
    }

    dio.interceptors.addAll([
      MangaDexEdgeInterceptor(),
      ?refererInterceptor,
      DioRejectInterceptor(
        rejector: (options) {
          if (options.uri.pathSegments.isEmpty) {
            return DioException.requestCancelled(
              requestOptions: options,
              reason: Exception('Try to access domain without path'),
            );
          }

          return null;
        },
      ),
      log.interceptor,
    ]);

    dio.interceptors.add(
      RetryInterceptor(
        dio: dio,
        retries: 4,
        retryDelays: retryDelays,
        logPrint: (msg) => log.log(msg, name: 'DioManager'),
      ),
    );

    return dio;
  }
}
