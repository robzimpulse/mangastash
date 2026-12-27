/// Dio interceptor that names the site of a source as the `Referer`.
///
/// Some image servers refuse a request that does not say which site shows the
/// image: Manga Katana answers 403 without it. A browser sends the start of the
/// site's address with each image of another host, and so does this interceptor.
///
/// Usage:
/// Pass one instance to `DioManager.create` and set [RefererInterceptor.refererOf].
library;

import 'package:dio/dio.dart';

/// Adds the `Referer` header to requests to the hosts of a source.
class RefererInterceptor extends Interceptor {
  /// The `Referer` for a host, or null for none. `DomainMangaRegistrar` sets
  /// it, because this module does not know the sources.
  String? Function(String host)? refererOf;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final referer = refererOf?.call(options.uri.host);
    if (referer != null) options.headers.putIfAbsent('referer', () => referer);
    handler.next(options);
  }
}
