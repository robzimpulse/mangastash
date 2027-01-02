/// Decides when a request may start, so that the app does not look like an
/// attack and one slow site does not hold up the others (#332).
///
/// - `api.mangadex.org`: 5 requests per second, and one image-address request
///   (`/at-home/server`) per 1.5 seconds. Both limits are documented.
/// - Each other host: 10 requests per second. Manga Dex gives no number for
///   its image hosts, so this one is our own choice.
/// - Each source except Manga Dex: one request at a time over all its hosts,
///   as a single reader does.
///
/// Usage:
/// ```dart
/// final leave = await queue.enter(uri);
/// try {
///   await queue.waitForStart(uri);
///   // send the request and read the whole body
/// } finally {
///   leave();
/// }
/// ```
library;

import 'package:clock/clock.dart';
import 'package:mutex/mutex.dart';

import '../interceptor/mangadex_edge_interceptor.dart';

class RequestQueue {
  /// [onWait] is called for each request that has to wait for its start time.
  RequestQueue({this.onWait});

  static const _apiHost = 'api.mangadex.org';
  static const _apiInterval = Duration(milliseconds: 200);
  static const _imageAddressInterval = Duration(milliseconds: 1500);
  static const _hostInterval = Duration(milliseconds: 100);

  final void Function(Uri uri, DateTime until)? onWait;

  /// Name of the source that owns a host, or null. `DomainMangaRegistrar` sets
  /// it, because this module does not know the sources.
  String? Function(String host)? sourceOf;

  /// Not the time of day, which the user can change.
  final Stopwatch _watch = clock.stopwatch()..start();

  /// When the next request with the same limit may start.
  final Map<String, Duration> _nextStarts = {};

  final Map<String, Mutex> _running = {};

  /// Names before a country ending that belong to the ending: everybody can
  /// have a site below `co.uk` (#379). Not the full public list, which is too
  /// large for a source that a user adds.
  static const _sharedEndings = {
    'ac',
    'co',
    'com',
    'edu',
    'go',
    'gov',
    'ne',
    'net',
    'or',
    'org',
  };

  /// [host] without its subdomains: `i1.mangakatana.com` gives
  /// `mangakatana.com`, and `m.site.co.uk` gives `site.co.uk`. An IP address
  /// or a single word stays as it is.
  static String domainOf(String host) {
    final labels = host.split('.');
    if (labels.length < 3 || int.tryParse(labels.last) != null) return host;
    final hasSharedEnding =
        labels.last.length == 2 &&
        _sharedEndings.contains(labels[labels.length - 2]);
    return labels.sublist(labels.length - (hasSharedEnding ? 3 : 2)).join('.');
  }

  /// Waits until no other request of the same source runs. Call the result
  /// when the request has ended, body included; a second call does nothing.
  /// Requests to Manga Dex never wait here.
  Future<void Function()> enter(Uri uri) async {
    if (MangaDexEdgeInterceptor.isEdgeHost(uri.host)) return () {};

    final source = sourceOf?.call(uri.host) ?? domainOf(uri.host);
    final mutex = _running.putIfAbsent(source, Mutex.new);
    await mutex.acquire();
    var isInside = true;
    return () {
      if (!isInside) return;
      isInside = false;
      mutex.release();
    };
  }

  /// Waits for the next free start time of the host of [uri].
  Future<void> waitForStart(Uri uri) async {
    for (final (key, interval) in _limitsOf(uri)) {
      final now = _watch.elapsed;
      final next = _nextStarts[key] ?? now;
      final wait = next > now ? next - now : Duration.zero;
      _nextStarts[key] = now + wait + interval;
      if (wait == Duration.zero) continue;

      onWait?.call(uri, clock.now().add(wait));
      await Future<void>.delayed(wait);
    }
  }

  /// The limits that count for [uri]: a name and the time between two starts.
  static List<(String, Duration)> _limitsOf(Uri uri) {
    if (uri.host != _apiHost) return [(uri.host, _hostInterval)];
    return [
      if (uri.path.startsWith('/at-home/server/'))
        ('$_apiHost/at-home', _imageAddressInterval),
      (_apiHost, _apiInterval),
    ];
  }
}
