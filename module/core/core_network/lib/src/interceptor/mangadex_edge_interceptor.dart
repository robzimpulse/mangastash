/// Dio interceptor for requests to MangaDex.
///
/// Strips User-Agent headers for MangaDex hosts (`mangadex.org`,
/// `mangadex.network` and all their subdomains) so dart:io's default Dart
/// User-Agent is used instead of a browser-like User-Agent. `*.mangadex.org`
/// (api, uploads, www) redirects a browser to its POWBlock bot challenge, and
/// `*.mangadex.network` (chapter pages) answers it with an empty 404 for each
/// page that its cache does not hold yet, unless the request has a Referer of a
/// MangaDex host (issue #205).
/// Also rejects responses whose final URL is the POWBlock challenge page
/// (https://mangadex.org/edge/challenge) with a [DioException.badResponse].
///
/// Usage:
/// Add this interceptor to Dio's interceptors list before logging and retry interceptors:
/// `dio.interceptors.add(MangaDexEdgeInterceptor());`
library;

import 'package:dio/dio.dart';

import '../exception/bot_challenge_exception.dart';

/// Interceptor that strips User-Agent on MangaDex hosts and catches challenge redirects.
class MangaDexEdgeInterceptor extends Interceptor {
  /// Whether [host] is a MangaDex host, which refuses a browser User-Agent:
  /// `mangadex.org` (api, uploads, www — the latter serves the Manga Dex
  /// source icon) or `mangadex.network` (chapter pages), with subdomains.
  static bool isEdgeHost(String host) {
    return ['mangadex.org', 'mangadex.network'].any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (isEdgeHost(options.uri.host)) {
      // `headers` is dio's case-insensitive map, so `remove` drops any
      // casing. Never use `removeWhere` here: on a LinkedHashMap with custom
      // equality it leaves a deleted slot that makes the next insert throw a
      // TypeError (`List<dynamic>` is not a subtype of `String` of 'key1').
      options.headers.remove('user-agent');
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (isBotChallengeUri(response.realUri)) {
      handler.reject(
        DioException.badResponse(
          statusCode: response.statusCode ?? 200,
          requestOptions: response.requestOptions,
          response: response,
        ),
        true,
      );
      return;
    }
    handler.next(response);
  }
}
