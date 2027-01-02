/// Headless-webview runtime of core_network: page fetches, image fetches and
/// the JS source script runner.
///
/// Purpose: [HeadlessWebviewManager] loads pages in `HeadlessInAppWebView`s
/// with the platform UA, Cloudflare retry and diagnostics observer plumbing.
/// It implements [HeadlessWebviewUseCase] (`image` → data url; the old
/// `open` → parsed DOM entry point was removed with the Dart scrapers in
/// issue #115) and [RunSourceScriptUseCase] (spec §6): `runOnPage`
/// runs a source function inside a freshly loaded page and caches its JSON
/// result for 30 minutes (cache read/write failures are logged, never fatal);
/// `runOnBlank` runs URL builders in one warm, reused blank webview
/// (serialized; navigations off the blank page are cancelled; rebuilt after
/// a timeout, a platform error, or when found off the blank page). A page
/// whose main frame fails to load fails its caller at once
/// ([PageLoadException]; script runs: `loadFailed`). Disposes are bounded by
/// `disposeTimeout`;
/// `evict` drops a URL's cached script results. On Android all webviews share
/// one renderer process, so a script run that times out (or a warm blank page
/// that never loads) first terminates that renderer through
/// `MainActivity`'s `webview_renderer` channel (`_terminateRenderer`; that
/// side refuses while an open webview could not survive it, issue #306),
/// and every webview built here handles `onRenderProcessGone` (a dead renderer
/// fails every pending script call and every in-flight script-run page load at
/// once; the warm blank webview is discarded and its creation retried once)
/// and `onRenderProcessUnresponsive` (TERMINATE for script webviews). A
/// termination waits for that gone report before the timed-out webview is
/// disposed, and every webview is first released to `MainActivity`, then
/// waits for a running termination, then is disposed, so no half-disposed
/// webview is left to crash the app when the renderer dies (issues #241,
/// #264). Only a
/// script-run timeout and a blank-page load timeout terminate the renderer: a
/// heavy page that is merely slow to load never does. Every webview — page
/// fetch, script page, warm blank — is built by
/// [HeadlessWebviewManager._createWebview],
/// the single choke point for settings. A script's declared `hosts` are not
/// enforced (issue #195): a page can already navigate only within its own
/// scheme+host (and to Cloudflare's challenge host), and blocking other hosts
/// would break pages that load their files from them.
/// Script runs register only the `sourceResult`/`sourceError` JS handlers.
/// Usage: resolve via the locator (`HeadlessWebviewUseCase` /
/// `RunSourceScriptUseCase`, both aliased by `CoreNetworkRegistrar`). Tests
/// may inject `webviewFactory` (defaults to the real `HeadlessInAppWebView`
/// constructor) and `loadSourceCtx` (defaults to the bundled
/// `source_ctx.js` asset).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:ui' show Size;

import 'package:core_analytics/core_analytics.dart' hide NavigationAction;
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mutex/mutex.dart';

import '../exception/failed_parsing_html_exception.dart';
import '../exception/page_load_exception.dart';
import '../exception/script_evaluation_exception.dart';
import '../script/source_script_exception.dart';
import '../script/source_script_harness.dart';
import '../usecase/headless_webview_use_case.dart';
import '../usecase/run_source_script_use_case.dart';
import 'cloudflare_detector.dart';
import 'request_queue.dart';
import 'script_wrapper.dart';
import 'user_agent_manager.dart';

class _Key extends Equatable {
  final String url;
  final bool useCache;
  final Map<String, String> headers;
  final Duration? timeout;

  const _Key({
    required this.url,
    required this.useCache,
    this.headers = const {},
    this.timeout,
  });

  @override
  List<Object?> get props => [url, useCache, headers, timeout];
}

const List<String> _imgExt = [
  'jpeg',
  'jpg',
  'gif',
  'webp',
  'png',
  'ico',
  'bmp',
  'wbmp',
];

/// Completes [completer] from a `resolved` JS-handler call carrying a
/// data-url payload in [args]; every malformed shape (empty args, non-string
/// data, missing mime segment, unsupported extension) completes with an
/// error instead of leaving the caller hanging.
///
/// [log] gets only the format and the length: it keeps its entries in memory,
/// and a payload is often several megabytes (#355).
void handleResolvedImage(
  LogBox log,
  Completer<String> completer, {
  required List<dynamic> args,
  required String url,
}) {
  if (args.isEmpty) {
    log.log(
      'Failed to download image [$url]',
      extra: {'url': url},
      name: 'HeadlessWebviewManager',
    );
    completer.safeCompleteError(Exception('Empty response'));
    return;
  }

  final data = args.first;
  if (data is! String) {
    log.log(
      'Failed to download image [$url]',
      extra: {'url': url, 'type': data.runtimeType.toString()},
      name: 'HeadlessWebviewManager',
    );
    completer.safeCompleteError(Exception('Invalid response'));
    return;
  }

  final values = data.split(RegExp(r'[:;,]+'));
  // A malformed reader result (empty or non-data url) has no mime
  // segment; treat it as unsupported instead of crashing the handler.
  final ext = values.length > 1 ? values[1].split('/').lastOrNull : null;

  if (ext != null && _imgExt.contains(ext)) {
    log.log(
      'Success download image [$url]',
      name: 'HeadlessWebviewManager',
      extra: {'url': url, 'format': ext, 'length': data.length},
    );
    completer.safeComplete(data);
  } else {
    log.log(
      'Failed download image [$url]',
      name: 'HeadlessWebviewManager',
      error: Exception('Image format $ext not supported'),
      extra: {'url': url, 'format': ext, 'length': data.length},
    );
    completer.safeCompleteError(Exception('Image format $ext not supported'));
  }
}

/// Completes [completer] with an error from a `reject` JS-handler call.
void handleRejectedImage(
  LogBox log,
  Completer<String> completer, {
  required List<dynamic> args,
  required String url,
}) {
  log.log(
    'Failed to download image [$url]',
    name: 'HeadlessWebviewManager',
    extra: {'url': url, 'error': args.toString()},
  );
  completer.safeCompleteError(Exception('Error fetch image'));
}

/// The script injected into the page that fetches [url] with [headers] and
/// posts the data-url result through the `resolved`/`reject` bridge handlers.
/// An HTTP error status or an empty body is rejected.
///
/// Every Dart value is emitted through [jsLiteral] (JSON encoding plus
/// U+2028/2029 escaping) so arbitrary URLs and header maps stay valid JS
/// literals: raw interpolation here produced a SyntaxError whose only
/// symptom was the fetch hanging until its timeout (#213).
@visibleForTesting
String imageScript({required String url, Map<String, String>? headers}) {
  final fetchOptions =
      headers != null ? ', ${jsLiteral({'headers': headers})}' : '';
  return '''
        const toDataURL = url => fetch(url$fetchOptions)
          .then(response => {
            if (!response.ok) throw new Error('HTTP ' + response.status);
            return response.blob();
          })
          .then(blob => new Promise((resolve, reject) => {
            if (blob.size === 0) throw new Error('Empty image');
            const reader = new FileReader();
            reader.onloadend = () => resolve(reader.result);
            reader.onerror = reject;
            reader.readAsDataURL(blob);
          }));

        toDataURL(${jsLiteral(url)}).then(
          e => window.flutter_inappwebview.callHandler('resolved', e),
          e => window.flutter_inappwebview.callHandler('reject', String(e)),
        );
        ''';
}

/// Canonical cache key for the HTML cache: pages loaded with different
/// injected scripts produce different DOMs, so the scripts are part of the
/// key. Both the cache read and write in [_fetch] must go through this —
/// diverging keys mean scripted pages never hit the cache.
String htmlCacheKey(String url, {List<String> scripts = const []}) {
  if (scripts.isEmpty) return url;
  return [url, ...scripts].join('|');
}

/// Whether this [_fetch] caller may be served from (and written to) the
/// HTML cache. Callers that signal completion over the JS bridge
/// (`image()`, via [signalComplete]) resolve from a bridge payload, not
/// from the HTML string — a cache hit would return before any script runs,
/// so their completer would never fire and the pending future would hang.
bool shouldUseHtmlCache({required bool useCache, Future? signalComplete}) {
  return useCache && signalComplete == null;
}

/// Publishes the headless webview's real platform UA into [manager]
/// (first non-empty wins, enforced by `UserAgentManager.publish`).
///
/// Returns whether a UA was actually published: null/empty discoveries and
/// [getUA] failures return false (logged, never thrown) so the caller can
/// retry discovery on a later spawn instead of staying poisoned on the
/// static fallback for the session (review on #183).
Future<bool> publishDiscoveredUserAgent({
  required UserAgentManager manager,
  required Future<String?> Function() getUA,
  required LogBox log,
}) async {
  try {
    final userAgent = await getUA();
    if (userAgent == null || userAgent.trim().isEmpty) {
      return false;
    }
    manager.publish(userAgent);
    return true;
  } catch (e) {
    log.log(
      'Failed to discover webview user agent: $e',
      name: 'HeadlessWebviewManager',
    );
    return false;
  }
}

/// Builds a [HeadlessInAppWebView]; the parameters are the subset of the
/// real constructor this manager uses, so `HeadlessInAppWebView.new` is a
/// valid value. Tests inject fakes through it.
typedef HeadlessWebviewFactory =
    HeadlessInAppWebView Function({
      URLRequest? initialUrlRequest,
      InAppWebViewInitialData? initialData,
      UnmodifiableListView<UserScript>? initialUserScripts,
      InAppWebViewSettings? initialSettings,
      void Function(InAppWebViewController controller)? onWebViewCreated,
      void Function(InAppWebViewController controller, String? title)?
      onTitleChanged,
      void Function(InAppWebViewController controller, WebUri? url)?
      onLoadStart,
      void Function(InAppWebViewController controller, WebUri? url)? onLoadStop,
      void Function(InAppWebViewController controller, int progress)?
      onProgressChanged,
      void Function(
        InAppWebViewController controller,
        WebResourceRequest request,
        WebResourceError error,
      )?
      onReceivedError,
      void Function(
        InAppWebViewController controller,
        Size oldContentSize,
        Size newContentSize,
      )?
      onContentSizeChanged,
      void Function(
        InAppWebViewController controller,
        WebResourceRequest request,
        WebResourceResponse errorResponse,
      )?
      onReceivedHttpError,
      void Function(InAppWebViewController controller, LoadedResource resource)?
      onLoadResource,
      void Function(
        InAppWebViewController controller,
        ConsoleMessage consoleMessage,
      )?
      onConsoleMessage,
      Future<NavigationActionPolicy?> Function(
        InAppWebViewController controller,
        NavigationAction navigationAction,
      )?
      shouldOverrideUrlLoading,
      Future<WebViewRenderProcessAction?> Function(
        InAppWebViewController controller,
        WebUri? url,
      )?
      onRenderProcessUnresponsive,
      void Function(
        InAppWebViewController controller,
        RenderProcessGoneDetail detail,
      )?
      onRenderProcessGone,
    });

/// JavaScript probe for the DOM-ready gate of script pages: true once the
/// requested document (not the initial `about:blank`) has been parsed, i.e.
/// from `DOMContentLoaded` on. Script pages start on this instead of the
/// `load` event, which waits for every image and script on the page — a Weeb
/// Central chapter list (806 eager images) took 27s to fire it on an iOS
/// simulator (issue #115). Scripts wait for anything else they need with
/// `ctx.waitFor`.
const String scriptPageReadyProbe =
    "document.readyState !== 'loading' && location.href !== 'about:blank'";

/// Interval between [scriptPageReadyProbe] evaluations while a script page
/// loads.
const Duration _domReadyPollInterval = Duration(milliseconds: 200);

/// How long a loaded page may take to answer [cloudflareCheckProbe].
const Duration _checkPageTimeout = Duration(seconds: 3);

/// Whether a main-frame load error of [type] does not mean that the page is
/// broken: the load was cancelled or handed over (redirect, new navigation,
/// navigation policy), so the page can still arrive. iOS and macOS report the
/// policy case (WebKit error 102) as `UNKNOWN`. Such an error leaves the load
/// waiting; its timeout still bounds it.
@visibleForTesting
bool isIgnoredMainFrameError(WebResourceErrorType type) {
  if (type == WebResourceErrorType.CANCELLED) return true;
  if (type == WebResourceErrorType.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE) {
    return true;
  }
  return type == WebResourceErrorType.UNKNOWN &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);
}

/// Bundled `ctx` helpers evaluated ahead of every source script.
Future<String> _loadBundledSourceCtx() {
  return rootBundle.loadString('packages/core_network/assets/source_ctx.js');
}

/// A script call waiting for its `sourceResult`/`sourceError` bridge message.
typedef _PendingScript = ({
  Completer<Object?> completer,
  String function,
  String? url,
  Object owner,
});

/// The WebView renderer process died (crash, kill or termination) while a
/// warm blank page was loading; [HeadlessWebviewManager.runOnBlank] retries
/// once on a fresh webview.
class _RendererGoneException implements Exception {
  const _RendererGoneException();
}

/// Formats [duration] as seconds for timeout messages: `15` for whole
/// seconds, `0.05` otherwise.
String _seconds(Duration duration) {
  if (duration.inMilliseconds % 1000 == 0) return '${duration.inSeconds}';
  return '${duration.inMilliseconds / 1000}';
}

class HeadlessWebviewManager
    implements HeadlessWebviewUseCase, RunSourceScriptUseCase {
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Upper bound on each step of every webview teardown (release, wait for
  /// a renderer termination, native dispose) and of [_terminateRenderer]; a
  /// hung native call is logged and abandoned.
  static const Duration disposeTimeout = Duration(seconds: 2);

  /// How long a successful script result stays in the JSON result cache.
  static const Duration scriptCacheMaxAge = Duration(minutes: 30);

  /// Android channel to `MainActivity`'s renderer termination (see
  /// [_terminateRenderer]); unregistered on other platforms.
  static const MethodChannel _rendererChannel = MethodChannel(
    'com.robzimpulse.mangastash/webview_renderer',
  );

  /// Document loaded into the warm blank webview used by [runOnBlank].
  static const String _blankPage = '<html><head></head><body></body></html>';

  final LogBox _log;
  final HtmlCacheManager _htmlCacheManager;
  final UserAgentManager? _userAgentManager;
  final HeadlessWebviewFactory _webviewFactory;
  final Future<String> Function() _loadSourceCtx;

  bool _uaDiscoveryStarted = false;

  final Map<_Key, Future<String>> _cImage = {};
  final Map<int, HeadlessInAppWebView> _instances = {};

  /// Script-run page loads in flight, failed together when the shared
  /// renderer dies (see [_onRendererLost]).
  final Set<Completer<void>> _loadWaiters = {};

  /// Set while any [_terminateRenderer] waits for the renderer's death to
  /// be reported; shared by overlapping terminations (one renderer, one
  /// report). Completed and cleared by [_onRendererLost], or by the last
  /// waiter that leaves [_terminateRenderer] when no report came.
  Completer<void>? _rendererGone;

  /// How many [_terminateRenderer] calls are using [_rendererGone]; the last
  /// one to leave completes and clears a completer that is still set.
  int _rendererGoneWaiters = 0;

  /// Script calls awaiting their bridge message, keyed by call id.
  final Map<String, _PendingScript> _pendingScripts = {};
  final Random _random = Random.secure();

  /// Owner token of each warm blank webview: the only handlers that may
  /// settle a call run on it are the ones bound to this token.
  final Expando<Object> _blankOwners = Expando<Object>('blankOwner');

  /// Memoized `source_ctx.js` contents (loaded on the first script run).
  Future<String>? _sourceCtx;

  /// Warm blank webview shared by [runOnBlank]; null until first use and
  /// after a timeout/platform error discarded it.
  HeadlessInAppWebView? _blankWebview;
  final Mutex _blankMutex = Mutex();

  /// Shared with the Dio client, so that a source gets one request at a time
  /// from both.
  final RequestQueue _requestQueue;

  HeadlessWebviewManager({
    required this._log,
    required this._htmlCacheManager,
    this._userAgentManager,
    this._webviewFactory = HeadlessInAppWebView.new,
    this._loadSourceCtx = _loadBundledSourceCtx,
    RequestQueue? requestQueue,
  }) : _requestQueue = requestQueue ?? RequestQueue();

  Future<void> dispose() async {
    _blankWebview = null;
    // Copied: _disposeBounded untracks each instance (issue #217).
    await Future.wait([
      for (final instance in _instances.values.toList())
        _disposeBounded(instance),
    ]);
  }

  /// How many webviews are currently tracked for `MainActivity`'s renderer
  /// termination (see [_terminateRenderer]); exposed for the
  /// dispose-clears-the-map test (issue #217).
  @visibleForTesting
  int get trackedWebviewCount => _instances.length;

  @override
  Future<String> image(
    String url, {
    bool useCache = true,
    Map<String, String>? headers,
    Duration? timeout,
  }) {
    final key = _Key(
      url: url,
      useCache: useCache,
      headers: headers ?? {},
      timeout: timeout,
    );
    return _cImage.putIfAbsent(
      key,
      () => _imageInTurn(
        url,
        headers: headers,
        useCache: useCache,
        timeout: timeout,
      ).whenComplete(() {
        _cImage.remove(key);
      }),
    );
  }

  /// [_image] as soon as the queue lets it start (#332).
  Future<String> _imageInTurn(
    String url, {
    required bool useCache,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    final uri = Uri.parse(url);
    final leave = await _requestQueue.enter(uri);
    try {
      await _requestQueue.waitForStart(uri);
      return await _image(
        url,
        headers: headers,
        useCache: useCache,
        timeout: timeout,
      );
    } finally {
      leave();
    }
  }

  @override
  Future<ScriptRunResult> runOnPage({
    required String url,
    required String code,
    required String function,
    required String baseUrl,
    String? searchTerm,
    Duration? timeout,
    bool useCache = true,
    bool captureHtml = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    final key = sourceScriptCacheKey(
      url: url,
      function: function,
      code: code,
      searchTerm: searchTerm,
    );
    // A caller asking for the page HTML needs a real run; a cached value has
    // no page behind it.
    final cacheAllowed = useCache && !captureHtml;

    if (cacheAllowed) {
      // The cache is an optimisation: an unreadable or corrupt entry is a
      // miss, never a failure of a run that could otherwise succeed.
      try {
        final cached = await _htmlCacheManager.getFileFromCache(key);
        final data = await cached?.file.readAsString(encoding: utf8);
        if (data != null) {
          return ScriptRunResult(
            value: jsonDecode(data),
            elapsed: stopwatch.elapsed,
            fromCache: true,
          );
        }
      } catch (e) {
        _log.log(
          'Ignoring unreadable script cache entry [$key]: $e',
          name: 'HeadlessWebviewManager',
        );
      }
    }

    final uri = WebUri(url);
    final delegate = _log.inAppWebviewObserver;
    final effectiveTimeout = timeout ?? defaultTimeout;
    delegate.set(uri: uri, loading: true);

    HeadlessInAppWebView? webview;
    // Identifies this run's pending script call, so a dead renderer fails
    // exactly its call. Termination of an unresponsive renderer is only
    // allowed once the script itself runs: a heavy page that is merely slow
    // to load must not be killed.
    final owner = Object();
    var scriptRunning = false;
    // Completed with an error when the renderer dies (by termination or
    // otherwise) while this run's page is still loading, so the load fails
    // at once instead of waiting out its timeout and then wedging the NEW
    // renderer other calls already use.
    final rendererLost = Completer<void>()..future.ignore();
    _loadWaiters.add(rendererLost);
    try {
      // Same load stage and Cloudflare retry as page fetches; the title and
      // [cloudflareCheckProbe] decide whether the page is a challenge. A
      // challenged page is disposed before the retry loads a fresh one.
      await fetchWithCloudflareRetry(
        url: url,
        attemptCount: 2,
        delay: _cloudflareRetryDelay,
        onExhausted: (error) => delegate.set(error: error, loading: false),
        attempt: () async {
          await _disposeBounded(webview);
          webview = null;
          try {
            final loaded = await _loadPage(
              uri: uri,
              delegate: delegate,
              handlers: _scriptHandlers(owner),
              timeout: effectiveTimeout,
              readyOnDom: true,
              terminateWhenUnresponsive: () => scriptRunning,
              onRendererGone: _onRendererLost,
              rendererLost: rendererLost,
            );
            webview = loaded;
            final title = await loaded.webViewController?.getTitle().timeout(
              effectiveTimeout,
            );
            final isCheckPage = await _isCheckPage(loaded, rendererLost);
            return (isCheckPage ? cloudflareCheckMarker : '', title);
          } on _RendererGoneException {
            throw SourceScriptException(
              function: function,
              message:
                  '$function stopped: the WebView renderer process was '
                  'terminated while the page loaded',
              url: url,
              timedOut: true,
              loadFailed: true,
            );
          } on PageLoadException catch (e) {
            throw SourceScriptException(
              function: function,
              message: '$function could not load the page: ${e.description}',
              url: url,
              loadFailed: true,
            );
          } on TimeoutException {
            // A slow or wedged page load is a script-run failure like any
            // other: typed, with the function and URL, so the error UI and
            // the Fix source / recrawl logic have context. The renderer is
            // NOT terminated for it: a heavy page that is merely slow to
            // load must not be killed.
            throw SourceScriptException(
              function: function,
              message:
                  '$function timed out loading the page after '
                  '${_seconds(effectiveTimeout)}s',
              url: url,
              timedOut: true,
              loadFailed: true,
            );
          }
        },
      );

      final page = webview!;
      delegate.onRunJavascript(script: code);

      final Object? value;
      try {
        scriptRunning = true;
        value = await _invoke(
          webview: page,
          owner: owner,
          code: code,
          function: function,
          baseUrl: baseUrl,
          searchTerm: searchTerm,
          argsJson: '[]',
          pageFunction: true,
          timeout: effectiveTimeout,
          url: url,
        );
      } on SourceScriptException catch (e) {
        // A timed-out script may still be spinning (iOS keeps the page
        // alive): a snapshot would just wait out another full budget.
        if (!captureHtml || e.timedOut) rethrow;
        throw e.copyWith(html: await _snapshotHtml(page, effectiveTimeout));
      }

      final html = captureHtml
          ? await _snapshotHtml(page, effectiveTimeout)
          : null;

      if (cacheAllowed) {
        try {
          await _htmlCacheManager.putFile(
            key,
            utf8.encode(jsonEncode(value)),
            fileExtension: 'json',
            maxAge: scriptCacheMaxAge,
          );
        } catch (e) {
          _log.log(
            'Failed to cache script result [$key]: $e',
            name: 'HeadlessWebviewManager',
          );
        }
      }

      delegate.set(loading: false);
      return ScriptRunResult(
        value: value,
        html: html,
        elapsed: stopwatch.elapsed,
      );
    } catch (e, st) {
      delegate.set(error: e, stackTrace: st, loading: false);
      rethrow;
    } finally {
      _loadWaiters.remove(rendererLost);
      await _disposeBounded(webview);
    }
  }

  @override
  Future<Object?> runOnBlank({
    required String code,
    required String function,
    required String baseUrl,
    List<Object?> args = const [],
    Duration? timeout,
  }) async {
    final String argsJson;
    try {
      argsJson = jsonEncode(args);
    } catch (e) {
      throw SourceScriptException(
        function: function,
        message: 'Arguments are not JSON-encodable: $e',
      );
    }
    final effectiveTimeout = timeout ?? defaultTimeout;

    return _blankMutex.protect(() async {
      var webview = _blankWebview;
      if (webview == null) {
        webview = await _startBlankWebview(function, effectiveTimeout);
        _blankWebview = webview;
      }

      try {
        return await _invoke(
          webview: webview,
          owner: _blankOwners[webview]!,
          code: code,
          function: function,
          baseUrl: baseUrl,
          argsJson: argsJson,
          pageFunction: false,
          timeout: effectiveTimeout,
        );
      } finally {
        // No page survives a script call. A user script runs with the page's
        // full authority: it can navigate away (racing the navigation
        // policy's CANCEL), persist data:-page markup, or poison shared
        // globals (Object.prototype, JSON, Promise — all reachable through
        // the harness's indirect eval) that the NEXT call's harness would
        // run against. Discarding the webview per call is the only reliable
        // reset; the warm webview only saves one webview creation per call,
        // which is cheap next to the fetch a built URL leads to (review on
        // #194).
        await _discardBlankWebview();
      }
    });
  }

  @override
  Future<void> evict({required String url}) async {
    final prefix = 'script|$url|';
    final keys = await _htmlCacheManager.keys;
    await Future.wait([
      for (final key in keys)
        if (key.startsWith(prefix)) _htmlCacheManager.removeFile(key),
    ]);
  }

  Future<String> _image(
    String url, {
    bool useCache = true,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    // Ignored until awaited: the page can reject before anything listens, or
    // after the fetch already failed (issue #264).
    final completer = Completer<String>()..future.ignore();

    await _fetch(
      uri: WebUri(url),
      delegate: _log.inAppWebviewObserver,
      useCache: useCache,
      timeout: timeout,
      scripts: [imageScript(url: url, headers: headers)],
      javascriptHandlers: {
        'resolved':
            (JavaScriptHandlerFunctionData data) => handleResolvedImage(
              _log,
              completer,
              args: data.args,
              url: url,
            ),
        'reject':
            (JavaScriptHandlerFunctionData data) => handleRejectedImage(
              _log,
              completer,
              args: data.args,
              url: url,
            ),
      },
      signalComplete: completer.future,
    );

    return completer.future;
  }

  /// Loads [uri] in a headless webview, returning its post-JS HTML or the
  /// value of [signalComplete].
  ///
  /// [timeout] bounds both awaited stages independently — the page load,
  /// then the script/snapshot tail (script loop, [signalComplete] wait,
  /// getHtml/getTitle) — so worst-case wall time is `timeout × 2`; the
  /// per-script delays run inside the tail's budget. An upper bound on
  /// liveness, not on total duration.
  Future<String> _fetch({
    required WebUri uri,
    required InAppWebviewObserver delegate,
    UnmodifiableListView<UserScript>? initialUserScripts,
    Map<String, JavaScriptHandlerFunction>? javascriptHandlers,
    List<String> scripts = const [],
    bool useCache = true,
    Future? signalComplete,
    Duration? timeout,
  }) async {
    delegate.set(uri: uri, loading: true);
    final effectiveTimeout = timeout ?? defaultTimeout;
    final key = htmlCacheKey(uri.toString(), scripts: scripts);
    final cacheAllowed = shouldUseHtmlCache(
      useCache: useCache,
      signalComplete: signalComplete,
    );
    // Bridge-signalled callers resolve from the JS payload, never from the
    // cached HTML — skip the read entirely instead of decoding and then
    // discarding the file on every image fetch.
    if (cacheAllowed) {
      final cache = await _htmlCacheManager.getFileFromCache(key);
      final data = await cache?.file.readAsString(encoding: utf8);
      if (data != null) {
        delegate.set(uri: uri, html: data, loading: false);
        return data;
      }
    }

    // Renderer-loss wiring, mirroring runOnPage: every headless webview of
    // the app shares one Android renderer process, so a death while this
    // page loads must fail the fetch at once instead of waiting out its
    // whole timeout (issue #217 — the image path never registered a
    // waiter). terminateWhenUnresponsive stays unset: a heavy page must
    // not be killed for being slow to load.
    final rendererLost = Completer<void>()..future.ignore();
    _loadWaiters.add(rendererLost);
    try {
      // A Cloudflare challenge sometimes clears on a plain reload, so a
      // challenge-shaped snapshot is retried once in a fresh webview;
      // anything else (null html, timeouts) propagates as before.
      Future<(String, String?)> attempt() async {
        // Script errors arrive over the bridge —
        // evaluateJavascript neither awaits JS Promises nor reliably
        // surfaces uncaught JS errors. The bridge message can land shortly
        // AFTER evaluateJavascript resolves, so error checks race a short
        // grace window instead of trusting call ordering. Fresh per
        // attempt: a Cloudflare retry re-runs the scripts with clean state.
        ScriptEvaluationException? scriptError;
        final scriptErrorCompleter = Completer<void>();

        final handlers = {
          ...?javascriptHandlers,
          'scriptError': (JavaScriptHandlerFunctionData data) {
            final args = data.args;
            final report = args.firstOrNull;
            final index = report is Map ? report['script'] : '?';
            final error = report is Map ? report['error'] : args;
            _log.log(
              'Injected script #$index threw: $error',
              name: 'HeadlessWebviewManager',
              extra: {'url': uri.toString(), 'script': index, 'error': error},
            );
            scriptError = ScriptEvaluationException(
              scriptIndex: index is int ? index : -1,
              error: error.toString(),
              url: uri.toString(),
            );
            scriptErrorCompleter.safeComplete();
          },
        };

        final webview = await _loadPage(
          uri: uri,
          delegate: delegate,
          handlers: handlers,
          timeout: effectiveTimeout,
          initialUserScripts: initialUserScripts,
          scripts: scripts,
          onRendererGone: _onRendererLost,
          rendererLost: rendererLost,
        );

        // Everything after the load stage runs under one bounded wait: a
        // wedged renderer that never answers evaluateJavascript/getHtml/
        // getTitle would otherwise hang here forever and, via the dedupe
        // maps' whenComplete, poison every concurrent caller for this URL.
        Future<(String?, String?)> snapshot() async {
          // Bridge-signalled callers never get an answer from a challenge
          // page: return it at once, so the shared retry below runs instead
          // of the image script (issue #264).
          if (signalComplete != null) {
            final html = await webview.webViewController?.getHtml();
            final title = await webview.webViewController?.getTitle();
            if (isCloudflareChallenge(title: title, html: html)) {
              return (html, title);
            }
          }

          for (final (index, script) in scripts.indexed) {
            if (script.isEmpty) continue;
            await Future.delayed(const Duration(milliseconds: 250));
            // Wrapped so JS errors are reported over the bridge
            // (scriptError) instead of vanishing. The bridge call can land
            // just after evaluateJavascript resolves, hence the grace
            // window.
            await webview.webViewController?.evaluateJavascript(
              source: wrapScript(script, index: index),
            );
            delegate.onRunJavascript(script: script);
            await Future.any([
              scriptErrorCompleter.future,
              Future.delayed(const Duration(milliseconds: 500)),
            ]);
            if (scriptError != null) {
              throw scriptError!;
            }
          }

          await signalComplete;

          return (
            await webview.webViewController?.getHtml(),
            await webview.webViewController?.getTitle(),
          );
        }

        String? html;
        String? title;
        try {
          // The bridge wait is the image path's long phase: a renderer
          // death after the page loaded must fail the fetch at once too,
          // not wait out the whole timeout (issue #217, review on #231).
          final result = await Future.any<Object>([
            snapshot().timeout(effectiveTimeout),
            rendererLost.future.then<Object>(
              (_) => throw const _RendererGoneException(),
            ),
          ]);
          (html, title) = result as (String?, String?);
        } catch (e, st) {
          delegate.set(error: e, stackTrace: st, loading: false);
          // Bounded like the script runs' teardown (#217): a hung native
          // dispose must not hold _fetch — the dedupe map's whenComplete
          // can only drop the key once this settles.
          await _disposeBounded(webview);
          rethrow;
        }

        await _disposeBounded(webview);

        if (html == null) {
          delegate.set(error: Exception('Null Html'), loading: false);
          throw FailedParsingHtmlException(uri.toString());
        }

        return (html, title);
      }

      final (html, _) = await fetchWithCloudflareRetry(
        url: uri.toString(),
        attemptCount: 2,
        delay: _cloudflareRetryDelay,
        // Parity with the other failure paths: the observer (diagnostics
        // screen) must see the terminal error state when attempts run out,
        // not only the per-attempt ones.
        onExhausted: (error) => delegate.set(error: error, loading: false),
        attempt: attempt,
      );

      if (cacheAllowed) {
        await _htmlCacheManager.putFile(
          key,
          utf8.encode(html),
          fileExtension: 'html',
          maxAge: const Duration(minutes: 30),
        );
      }

      delegate.set(html: html, loading: false);
      return html;
    } finally {
      _loadWaiters.remove(rendererLost);
    }
  }

  /// Whether [cloudflareCheckProbe] finds a check page in [page]. A page that
  /// does not answer counts as a normal one: the script call that follows then
  /// times out and, on Android, frees the blocked renderer. Ends at once with
  /// a [_RendererGoneException] when [rendererLost] completes.
  Future<bool> _isCheckPage(
    HeadlessInAppWebView page,
    Completer<void> rendererLost,
  ) async {
    final controller = page.webViewController;
    if (controller == null) return false;
    try {
      final answer = await Future.any<Object?>([
        controller.evaluateJavascript(source: cloudflareCheckProbe),
        rendererLost.future.then<Object?>(
          (_) => throw const _RendererGoneException(),
        ),
      ]).timeout(_checkPageTimeout);
      return answer == true;
    } on _RendererGoneException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  /// Logged pause between Cloudflare retry attempts (shared by [_fetch] and
  /// [runOnPage]).
  Future<void> _cloudflareRetryDelay(Duration duration) async {
    _log.log(
      'Cloudflare challenge page detected, retrying in $duration',
      name: 'HeadlessWebviewManager',
    );
    await Future.delayed(duration);
  }

  /// Shared load stage of page fetches and page script runs: builds a
  /// webview for [uri] with [handlers], runs it and waits (bounded by
  /// [timeout]) for load start plus load stop. Returns the live webview — the
  /// caller owns it and must dispose it via [_disposeBounded]. On failure the
  /// webview is disposed, the observer gets the error, and the error is
  /// rethrown; a main-frame load error fails at once with a
  /// [PageLoadException].
  Future<HeadlessInAppWebView> _loadPage({
    required WebUri uri,
    required InAppWebviewObserver delegate,
    required Map<String, JavaScriptHandlerFunction> handlers,
    required Duration timeout,
    UnmodifiableListView<UserScript>? initialUserScripts,
    List<String> scripts = const [],
    bool readyOnDom = false,
    bool Function()? terminateWhenUnresponsive,
    void Function()? onRendererGone,
    Completer<void>? rendererLost,
  }) async {
    final onLoadStartCompleter = Completer();
    final onLoadStopCompleter = Completer();
    // Ignored: an error can arrive after the load already settled.
    final onLoadErrorCompleter = Completer<void>()..future.ignore();

    final webview = _createWebview(
      initialUrlRequest: URLRequest(url: uri),
      initialUserScripts: initialUserScripts,
      handlers: handlers,
      delegate: delegate,
      scripts: scripts,
      onLoadStart: () => onLoadStartCompleter.safeComplete(),
      onLoadStop: () => onLoadStopCompleter.safeComplete(),
      onLoadError: (error) => onLoadErrorCompleter.safeCompleteError(
        PageLoadException(uri.toString(), error.description),
      ),
      terminateWhenUnresponsive: terminateWhenUnresponsive,
      onRendererGone: onRendererGone,
    );

    // Stops the DOM-ready poll once the load settles either way.
    var settled = false;
    try {
      final loaded = Future.wait([
        webview.run(),
        onLoadStartCompleter.future,
        Future.any([
          onLoadStopCompleter.future,
          onLoadErrorCompleter.future,
          if (readyOnDom)
            onLoadStartCompleter.future.then(
              (_) => _waitDomReady(webview, isSettled: () => settled),
            ),
        ]),
        // Eager: a load error must not wait for the other futures.
      ], eagerError: true);
      await Future.any<Object?>([
        loaded,
        if (rendererLost != null)
          rendererLost.future.then<Object?>(
            (_) => throw const _RendererGoneException(),
          ),
      ]).timeout(timeout);
    } catch (e, st) {
      delegate.set(error: e, stackTrace: st, loading: false);
      // Bounded like every other teardown (#217): a hung native dispose in
      // the load-failure path must not hold the caller past its own error.
      await _disposeBounded(webview);
      rethrow;
    } finally {
      settled = true;
    }

    return webview;
  }

  /// Completes once [webview]'s requested document is parsed
  /// ([scriptPageReadyProbe]), polling every [_domReadyPollInterval] until
  /// [isSettled] reports that the load already ended (load event, error or
  /// timeout). A probe that throws (no document yet) is retried.
  Future<void> _waitDomReady(
    HeadlessInAppWebView webview, {
    required bool Function() isSettled,
  }) async {
    while (!isSettled()) {
      try {
        final ready = await webview.webViewController?.evaluateJavascript(
          source: scriptPageReadyProbe,
        );
        if (ready == true) return;
      } catch (_) {
        // The document is not available yet; poll again.
      }
      await Future<void>.delayed(_domReadyPollInterval);
    }
    // The load settled first and already decided the outcome.
    await Completer<void>().future;
  }

  /// The single construction path for every headless webview (page fetches,
  /// script pages, the warm blank page) and therefore the choke point where
  /// webview settings are enforced (a script's declared `hosts` are not, see
  /// the library doc). Registers exactly [handlers] on the controller, reports
  /// lifecycle events to [delegate] when given, kicks off platform UA
  /// discovery, and tracks the instance for [dispose]. Pages loaded from
  /// [initialUrlRequest] may only navigate within its scheme+host (Cloudflare
  /// challenge hops excepted); the blank page ([initialData]) installs no
  /// navigation policy so its own load is never cancelled.
  HeadlessInAppWebView _createWebview({
    URLRequest? initialUrlRequest,
    InAppWebViewInitialData? initialData,
    UnmodifiableListView<UserScript>? initialUserScripts,
    required Map<String, JavaScriptHandlerFunction> handlers,
    InAppWebviewObserver? delegate,
    List<String> scripts = const [],
    required void Function() onLoadStart,
    required void Function() onLoadStop,
    required void Function(WebResourceError error) onLoadError,
    bool Function()? terminateWhenUnresponsive,
    void Function()? onRendererGone,
  }) {
    final origin = initialUrlRequest?.url;

    final webview = _webviewFactory(
      initialUserScripts: initialUserScripts,
      initialUrlRequest: initialUrlRequest,
      initialData: initialData,
      initialSettings: InAppWebViewSettings(
        isInspectable: true,
        javaScriptEnabled: true,
        supportZoom: false,
      ),
      onWebViewCreated: (controller) {
        if (origin != null) {
          delegate?.onWebViewCreated(uri: origin, scripts: scripts);
        }
        for (final handler in handlers.entries) {
          controller.addJavaScriptHandler(
            handlerName: handler.key,
            callback: handler.value,
          );
        }
        // The headers override is gone so the webview sends its real
        // platform UA; publish it once per manager for Dio to reuse.
        // Fire-and-forget: discovery must never block or fail a fetch.
        // A failed discovery (null/empty/throw) resets the once-guard so
        // the next spawn retries instead of pinning the static fallback.
        final userAgentManager = _userAgentManager;
        if (userAgentManager != null && !_uaDiscoveryStarted) {
          _uaDiscoveryStarted = true;
          unawaited(
            publishDiscoveredUserAgent(
              manager: userAgentManager,
              getUA: () async {
                final userAgent = await controller.evaluateJavascript(
                  source: 'navigator.userAgent',
                );
                return userAgent?.toString();
              },
              log: _log,
            ).then((published) {
              if (!published) {
                _uaDiscoveryStarted = false;
              }
            }),
          );
        }
      },
      onTitleChanged: (_, name) {
        delegate?.onTitleChanged(title: name);
      },
      onLoadStart: (_, uri) {
        delegate?.onLoadStart(uri: uri?.uriValue);
        onLoadStart();
      },
      onLoadStop: (_, uri) {
        delegate?.onLoadStop(uri: uri?.uriValue);
        onLoadStop();
      },
      onProgressChanged: (controller, progress) {
        delegate?.onProgressChanged(progress: progress);
      },
      onReceivedError: (_, request, error) {
        delegate?.onReceivedError(
          request: request.toMap(),
          error: error.toMap(),
        );
        // Chromium reports an error for every failed resource, not only the
        // page: a failing <head> stylesheet must not settle the load, or the
        // script runs on a half-parsed page (issue #242: Manhua Plus,
        // net::ERR_BLOCKED_BY_ORB, 25 KB of 170 KB parsed). Unknown (null)
        // counts as the page.
        if (request.isForMainFrame != false &&
            !isIgnoredMainFrameError(error.type)) {
          onLoadError(error);
        }
      },
      // Android (API 29+): every WebView of the app shares ONE renderer
      // process, so a script that spins (`while(true){}`) outlives the
      // webview that started it and wedges every later call. Terminating
      // the unresponsive renderer is the only way out; the plugin then
      // requires onRenderProcessGone to be handled (it also enables the
      // plugin's useOnRenderProcessGone), otherwise the app itself dies with
      // the renderer. Not delivered on other platforms.
      onRenderProcessUnresponsive: (_, url) async {
        final terminate = terminateWhenUnresponsive?.call() ?? false;
        _log.log(
          'WebView renderer unresponsive '
          '(${terminate ? 'terminating' : 'left running'})',
          name: 'HeadlessWebviewManager',
          extra: {'url': url?.toString()},
        );
        return terminate ? WebViewRenderProcessAction.TERMINATE : null;
      },
      onRenderProcessGone: (_, detail) {
        _log.log(
          'WebView renderer process gone (crashed: ${detail.didCrash})',
          name: 'HeadlessWebviewManager',
        );
        onRendererGone?.call();
      },
      onContentSizeChanged: (_, prev, curr) {
        delegate?.onContentSizeChanged(previous: prev, current: curr);
      },
      onReceivedHttpError: (_, request, response) {
        delegate?.onReceivedHttpError(
          request: request.toMap(),
          response: response.toMap(),
        );
      },
      onLoadResource: (_, resource) {
        delegate?.onLoadResource(resource: resource.toMap());
      },
      onConsoleMessage: (controller, message) {
        delegate?.onConsoleMessage(message: message.toMap());
      },
      shouldOverrideUrlLoading:
          origin == null
              // Blank page: only its own about:blank load may proceed. A URL
              // builder that navigates must not turn the warm webview into a
              // remote page — or an attacker-chosen data: page — that later
              // calls (and the bridge) run on.
              ? (_, action) async {
                return _isBlankUrl(action.request.url)
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL;
              }
              : (_, action) async {
                final destination = action.request.url;
                final isCloudFlare = action.isCloudFlare(origin);
                delegate?.shouldOverrideUrlLoading(
                  action: action.toMap(),
                  extra: {'is_cloudflare': isCloudFlare},
                );

                if (destination == null) {
                  return NavigationActionPolicy.CANCEL;
                }

                final isSame = [
                  destination.scheme == origin.scheme,
                  destination.host == origin.host,
                ].every((e) => e);

                if (isCloudFlare) {
                  return NavigationActionPolicy.ALLOW;
                }

                return isSame
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL;
              },
    );

    _instances[webview.hashCode] = webview;
    return webview;
  }

  /// Whether [url] is still the warm blank page (`about:blank`). A `data:`
  /// URL is deliberately NOT blank: it is markup a script navigated to, so
  /// the navigation policy cancels it, and treating it as blank here would
  /// keep the attacker page alive (review on #194).
  static bool _isBlankUrl(Uri? url) => url?.scheme == 'about';

  /// [_disposeWebview] for every teardown: bounded by [disposeTimeout] and
  /// never throwing (logged), so a hung or failing native dispose can
  /// neither hold the warm-blank mutex nor mask the call's real outcome.
  /// On Android the webview is first handed to `MainActivity`
  /// ([_releaseWebview]). While a termination waits for its gone report, the
  /// dispose waits too: a webview disposed in that window no longer handles
  /// the report, and Android would kill the app (issue #241). A termination
  /// can start during the release or right after another one, so the check
  /// repeats until none is left; it ends because [_terminateRenderer] is
  /// bounded and always completes [_rendererGone].
  Future<void> _disposeBounded(HeadlessInAppWebView? webview) async {
    if (webview != null) await _releaseWebview(webview);
    for (var gone = _rendererGone; gone != null; gone = _rendererGone) {
      await gone.future.timeout(disposeTimeout).catchError((_) {});
    }
    // No await between the last check above and the dispose call.
    try {
      await _disposeWebview(webview)?.timeout(disposeTimeout);
    } catch (e) {
      _log.log(
        'Failed to dispose headless webview: $e',
        name: 'HeadlessWebviewManager',
      );
    }
  }

  /// Tells `MainActivity` (Android only) that [webview] is about to be
  /// disposed, so it can destroy the native WebView before the next renderer
  /// termination.
  ///
  /// A disposed webview stays attached to the shared renderer until its
  /// `about:blank` load finishes, but the plugin has already swapped in a
  /// plain WebViewClient that does not handle `onRenderProcessGone`; if the
  /// renderer is terminated in that window, Android kills the whole app
  /// (issue #241). The plugin also drops the webview from its own map on
  /// dispose, so it must be released first. Bounded by [disposeTimeout] and
  /// never throwing (logged): a failed release must not block the dispose.
  Future<void> _releaseWebview(HeadlessInAppWebView webview) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _rendererChannel
          .invokeMethod<void>('release', {'id': webview.id})
          .timeout(disposeTimeout);
    } catch (e) {
      _log.log(
        'Failed to release headless webview: $e',
        name: 'HeadlessWebviewManager',
      );
    }
  }

  /// Untracks and disposes [webview]; null is a no-op.
  Future<void>? _disposeWebview(HeadlessInAppWebView? webview) {
    if (webview == null) return null;
    _instances.remove(webview.hashCode);
    return webview.dispose();
  }

  /// A fresh unguessable call id (128 random bits): a page's own script can
  /// read nothing about calls running in other webviews, and cannot guess
  /// their ids either.
  String _newCallId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return 'call-${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  /// JS handlers for script runs — the only channel a source script has to
  /// the app. Both accept data only and settle the pending call whose
  /// `callId` they carry, and only when that call belongs to [owner] (the
  /// webview the handlers are registered on): a page loaded in another
  /// webview cannot settle it. Unknown/late ids are ignored.
  Map<String, JavaScriptHandlerFunction> _scriptHandlers(Object owner) {
    return {
      'sourceResult': (JavaScriptHandlerFunctionData data) {
        _settleScript(data.args, isError: false, owner: owner);
        return null;
      },
      'sourceError': (JavaScriptHandlerFunctionData data) {
        _settleScript(data.args, isError: true, owner: owner);
        return null;
      },
    };
  }

  /// The `line`/`column` the harness posted with a `sourceError`, if any.
  static ({int line, int? column})? _postedLocation(Map<dynamic, dynamic> p) {
    final line = p['line'];
    if (line is! num) return null;
    final column = p['column'];
    return (line: line.toInt(), column: column is num ? column.toInt() : null);
  }

  /// Completes the pending script call addressed by a bridge message.
  void _settleScript(
    List<dynamic> args, {
    required bool isError,
    required Object owner,
  }) {
    final payload = args.firstOrNull;
    if (payload is! Map) return;
    final pending = _pendingScripts[payload['callId']];
    if (pending == null || !identical(pending.owner, owner)) return;

    if (isError) {
      final message = payload['message']?.toString() ?? 'Unknown error';
      final stack = payload['stack']?.toString() ?? '';
      // Errors the harness or a ctx helper raised carry no script line on any
      // platform (Chromium would otherwise report the awaiting script frame).
      // WebKit's stack for eval'd code has no file/line: fall back to the
      // numeric line/column the harness reads off the thrown Error.
      final location =
          payload['fromHarness'] == true
              ? null
              : parseScriptLocation(stack) ?? _postedLocation(payload);
      _log.log(
        'Source script ${pending.function} threw: $message',
        name: 'HeadlessWebviewManager',
        extra: {'url': pending.url, 'function': pending.function, 'stack': stack},
      );
      pending.completer.safeCompleteError(
        SourceScriptException(
          function: pending.function,
          message: message,
          line: location?.line,
          column: location?.column,
          // The raw stack names the failing helper/frame inside the script;
          // the fix prompt includes it (empty means the harness raised).
          stack: stack.isEmpty ? null : stack,
          url: pending.url,
        ),
      );
      return;
    }

    try {
      pending.completer.safeComplete(jsonDecode('${payload['value']}'));
    } on FormatException catch (e) {
      pending.completer.safeCompleteError(
        SourceScriptException(
          function: pending.function,
          message: 'Invalid result JSON: ${e.message}',
          url: pending.url,
        ),
      );
    }
  }

  /// Kills the shared WebView renderer process (Android only).
  ///
  /// All WebViews of an Android app share one renderer, so a script that
  /// never returns (`while(true){}`) keeps burning CPU after its webview is
  /// disposed and every later webview hangs on it. Chromium's hang monitor
  /// (`onRenderProcessUnresponsive`) needs input events and never fires for
  /// a headless webview, and neither the plugin nor `chrome://kill` navigation
  /// offers a way out (both verified on WebView 109), so `MainActivity`
  /// exposes `WebView.getWebViewRenderProcess().terminate()` on
  /// [_rendererChannel]. The next webview then gets a fresh process;
  /// webviews still attached see `onRenderProcessGone`. After a successful
  /// termination this waits for that report (at most [disposeTimeout], then
  /// [_onRendererLost] runs anyway): Chromium sends it asynchronously, and a
  /// webview disposed before it arrives no longer handles it, so Android
  /// would kill the app (issue #241). Bounded and never throwing: it must
  /// not mask the timeout being reported. iOS gives every WKWebView its own
  /// process, so disposing is enough there.
  Future<void> _terminateRenderer() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    // Set before the call: the report can arrive before it returns.
    final gone = _rendererGone ??= Completer<void>();
    _rendererGoneWaiters++;
    try {
      _log.log(
        'Terminating the WebView renderer process of a script that never '
        'answered',
        name: 'HeadlessWebviewManager',
      );
      final terminated = await _rendererChannel
          .invokeMethod<bool>('terminate')
          .timeout(disposeTimeout);
      if (!(terminated ?? false)) return;
      try {
        await gone.future.timeout(disposeTimeout);
      } on TimeoutException {
        _log.log(
          'The terminated WebView renderer was never reported gone',
          name: 'HeadlessWebviewManager',
        );
        _onRendererLost();
      }
    } catch (e) {
      _log.log(
        'Failed to terminate the WebView renderer: $e',
        name: 'HeadlessWebviewManager',
      );
    } finally {
      // Only the last waiter clears it: an overlapping termination may still
      // wait for the same report (review on #246). It can be a later
      // completer than [gone]. Completing it frees the disposes that wait for
      // a report that never comes (issue #264).
      if (--_rendererGoneWaiters == 0) {
        _rendererGone?.safeComplete();
        _rendererGone = null;
      }
    }
  }

  /// The shared renderer process died (a platform `onRenderProcessGone`, or
  /// our own termination): no bridge reply will ever arrive for any pending
  /// script call and no in-flight script-run page load will finish, so fail
  /// them all at once instead of letting each wait out its timeout.
  /// Reported as a timeout (the script stopped answering).
  void _onRendererLost() {
    for (final pending in _pendingScripts.values) {
      pending.completer.safeCompleteError(
        SourceScriptException(
          function: pending.function,
          message:
              '${pending.function} stopped responding: the WebView renderer '
              'process was terminated',
          url: pending.url,
          timedOut: true,
        ),
      );
    }
    for (final waiter in _loadWaiters.toList()) {
      waiter.safeCompleteError(const _RendererGoneException());
    }
    _rendererGone?.safeComplete();
    _rendererGone = null;
  }

  /// Evaluates the source harness for [function] in [webview] and awaits its
  /// bridge reply, bounded by [timeout] (evaluation included). A timeout
  /// becomes a [SourceScriptException] with `timedOut: true`; platform errors
  /// propagate unchanged.
  Future<Object?> _invoke({
    required HeadlessInAppWebView webview,
    required Object owner,
    required String code,
    required String function,
    required String baseUrl,
    String? searchTerm,
    required String argsJson,
    required bool pageFunction,
    required Duration timeout,
    String? url,
  }) async {
    final ctxJs = await _sourceCtxOnce();
    final callId = _newCallId();
    final completer = Completer<Object?>();
    // The bridge reply can land before evaluateJavascript's own reply; a
    // listener must exist from the start or an early sourceError completes
    // a listener-less future and surfaces as an uncaught (fatal) error. The
    // awaits below still observe the outcome.
    completer.future.ignore();
    _pendingScripts[callId] = (
      completer: completer,
      function: function,
      url: url,
      owner: owner,
    );

    try {
      return await Future(() async {
        await webview.webViewController?.evaluateJavascript(
          source: buildSourceHarness(
            ctxJs: ctxJs,
            code: code,
            function: function,
            argsJson: argsJson,
            callId: callId,
            baseUrl: baseUrl,
            searchTerm: searchTerm,
            pageFunction: pageFunction,
          ),
        );
        return completer.future;
      }).timeout(timeout);
    } on TimeoutException {
      // The script never answered and may still be spinning (Android keeps
      // it running in the shared renderer after the webview is disposed).
      await _terminateRenderer();
      throw SourceScriptException(
        function: function,
        message: '$function timed out after ${_seconds(timeout)}s',
        url: url,
        timedOut: true,
      );
    } finally {
      _pendingScripts.remove(callId);
    }
  }

  /// Raw page HTML for diagnostics; null when the renderer cannot answer in
  /// [timeout] (never masks the error being reported).
  Future<String?> _snapshotHtml(
    HeadlessInAppWebView webview,
    Duration timeout,
  ) async {
    try {
      return await webview.webViewController?.getHtml().timeout(timeout);
    } catch (e) {
      _log.log(
        'Failed to capture page html: $e',
        name: 'HeadlessWebviewManager',
      );
      return null;
    }
  }

  /// `source_ctx.js`, loaded once and memoized; a failed load is forgotten
  /// so the next script run retries it.
  Future<String> _sourceCtxOnce() {
    return _sourceCtx ??= Future.sync(_loadSourceCtx).catchError((
      Object e,
      StackTrace st,
    ) {
      _sourceCtx = null;
      Error.throwWithStackTrace(e, st);
    });
  }

  /// Builds the warm blank webview for [runOnBlank] and waits (bounded by
  /// [timeout], the calling script's budget) for its page to load; disposed
  /// on failure, rethrowing (a [TimeoutException] on a stuck load, a
  /// [PageLoadException] at once on a load error).
  Future<HeadlessInAppWebView> _warmBlankWebview(Duration timeout) async {
    final onLoadStopCompleter = Completer();
    // Ignored: an error can arrive after the load already settled.
    final onLoadErrorCompleter = Completer<void>()..future.ignore();
    final onGoneCompleter = Completer<void>();

    final owner = Object();
    late final HeadlessInAppWebView webview;
    webview = _createWebview(
      initialData: InAppWebViewInitialData(
        data: _blankPage,
        baseUrl: WebUri('about:blank'),
      ),
      handlers: _scriptHandlers(owner),
      onLoadStart: () {},
      onLoadStop: () => onLoadStopCompleter.safeComplete(),
      onLoadError: (error) => onLoadErrorCompleter.safeCompleteError(
        PageLoadException('about:blank', error.description),
      ),
      // Nothing legitimate runs on the blank page for long: an unresponsive
      // renderer here is a leftover runaway script's.
      terminateWhenUnresponsive: () => true,
      onRendererGone: () {
        onGoneCompleter.safeComplete();
        _onRendererLost();
        if (identical(_blankWebview, webview)) {
          _blankWebview = null;
          unawaited(_disposeBounded(webview));
        }
      },
    );

    _blankOwners[webview] = owner;
    try {
      await Future.wait([
        webview.run(),
        Future.any([
          onLoadStopCompleter.future,
          onLoadErrorCompleter.future,
          onGoneCompleter.future.then<void>(
            (_) => throw const _RendererGoneException(),
          ),
        ]),
        // Eager: a load error must not wait for the other futures.
      ], eagerError: true).timeout(timeout);
    } catch (e) {
      // A blank page that never loads is typically a renderer wedged by an
      // earlier runaway script: kill it so the next call gets a fresh one.
      if (e is TimeoutException) await _terminateRenderer();
      await _disposeBounded(webview);
      rethrow;
    }
    return webview;
  }

  /// [_warmBlankWebview] for [runOnBlank]: failures become
  /// [SourceScriptException]s for [function], and a renderer that dies while
  /// the page loads (e.g. terminated because a previous runaway script left
  /// it wedged) is retried once, on a fresh renderer.
  Future<HeadlessInAppWebView> _startBlankWebview(
    String function,
    Duration timeout,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _warmBlankWebview(timeout);
      } on _RendererGoneException {
        if (attempt == 0) continue;
        throw SourceScriptException(
          function: function,
          message:
              '$function could not start the script runner (the WebView '
              'renderer process was terminated)',
          loadFailed: true,
        );
      } on PageLoadException catch (e) {
        throw SourceScriptException(
          function: function,
          message:
              '$function could not start the script runner '
              '(${e.description})',
          loadFailed: true,
        );
      } on TimeoutException {
        throw SourceScriptException(
          function: function,
          // The script never ran (typically no network): do not word it
          // like a script fault.
          message:
              '$function could not start the script runner '
              '(blank page did not load after ${_seconds(timeout)}s)',
          timedOut: true,
          loadFailed: true,
        );
      }
    }
  }

  /// Disposes and forgets the warm blank webview so the next [runOnBlank]
  /// builds a fresh one.
  Future<void> _discardBlankWebview() async {
    final webview = _blankWebview;
    _blankWebview = null;
    await _disposeBounded(webview);
  }
}
