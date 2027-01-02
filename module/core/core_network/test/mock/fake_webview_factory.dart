// Shared headless-webview fake for the HeadlessWebviewManager suites
// (issue #217 review): FakeWebviewFactory records every construction and
// returns a fake whose page "loads" on run(). Knobs cover hung disposes,
// hung/gone loads, bridge replies and the Android render-process callbacks;
// see the field docs below. Consumed by source_script_runner_test.dart and
// headless_webview_manager_test.dart.
//
// Run from either suite: fvm flutter test test/manager
import 'dart:async';
import 'dart:collection';
import 'dart:ui' show Size;

import 'package:core_network/src/manager/cloudflare_detector.dart';
import 'package:core_network/src/manager/headless_webview_manager.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mocktail/mocktail.dart';

/// Identity-hashed like the real webview: every mocktail [Mock] has hash code
/// 0, and the manager tracks its webviews by hash code.
class MockHeadlessWebview extends Mock implements HeadlessInAppWebView {
  @override
  int get hashCode => identityHashCode(this);

  @override
  bool operator ==(Object other) => identical(this, other);
}

class MockWebviewController extends Mock implements InAppWebViewController {}

/// Android render-process callbacks a webview was constructed with.
typedef RenderProcessCallbacks = ({
  InAppWebViewController controller,
  Future<WebViewRenderProcessAction?> Function(
    InAppWebViewController controller,
    WebUri? url,
  )?
  unresponsive,
  void Function(
    InAppWebViewController controller,
    RenderProcessGoneDetail detail,
  )?
  gone,
});

/// Bridge message a fake page posts back for a harness call.
typedef FakeReply = ({String handler, Map<String, Object?> payload});

/// Webview factory that records every construction and returns a fake whose
/// page "loads" on `run()`. Scripts never answer unless [reply] is set; then
/// each evaluated harness gets [reply]'s message (with its `callId`) posted
/// to the registered JS handler, as the real bridge would.
///
/// Knobs: [replyEarly] posts the reply synchronously *before* the
/// `evaluateJavascript` future completes (a device can deliver the bridge
/// message ahead of the evaluate reply); [currentUrl] is what `getUrl()`
/// reports; [disposeHangs] makes `dispose()` never complete; [loadHangs]
/// makes the page never finish loading. Every `shouldOverrideUrlLoading`
/// callback handed to the factory is kept in [policies]. The Android
/// render-process callbacks of each construction are kept in [renderProcess]
/// (same index as [created]); [goneOnRun] makes `run()` report the renderer
/// as gone instead of finishing the load, for the first [goneOnRunCount]
/// constructions. [loadErrors] reports resource errors right after
/// `onLoadStart`, one per entry, with that entry as `isForMainFrame` and
/// [loadErrorType] as type. [titles] is what `getTitle()` reports.
class FakeWebviewFactory {
  int calls = 0;
  final List<MockHeadlessWebview> created = [];
  final List<
    Future<NavigationActionPolicy?> Function(
      InAppWebViewController controller,
      NavigationAction navigationAction,
    )?
  >
  policies = [];
  FakeReply Function()? reply;
  bool replyEarly = false;
  WebUri? currentUrl = WebUri('about:blank');
  bool disposeHangs = false;
  bool loadHangs = false;
  bool goneOnRun = false;

  /// The page starts loading but its `load` event (`onLoadStop`) never
  /// fires, as on a page with hundreds of eager images.
  bool loadStopNever = false;

  /// Resource errors `run()` reports right after `onLoadStart`, in order:
  /// each entry is that error's `isForMainFrame` (null = unknown, as on
  /// platforms that do not tell).
  List<bool?> loadErrors = [];

  /// Type of every error in [loadErrors].
  WebResourceErrorType loadErrorType = WebResourceErrorType.UNKNOWN;

  /// Page title per construction (same index as [created]); `'Page'` for
  /// constructions past its end.
  List<String> titles = [];

  /// Whether the page is a check page of Cloudflare ([cloudflareCheckProbe]),
  /// per construction (same index as [created]); false past its end.
  List<bool> checkPages = [];

  /// The page never answers [cloudflareCheckProbe], as when a script of the
  /// site blocks it.
  bool checkProbeHangs = false;

  /// What the DOM-ready probe ([scriptPageReadyProbe]) evaluates to.
  bool domReady = false;

  /// How many times the DOM-ready probe was evaluated.
  int domProbes = 0;

  /// Registered JS handlers per construction (same index as [created]).
  final List<Map<String, Function>> handlerMaps = [];

  /// Every call id the harness was evaluated with, in order.
  final List<String> callIds = [];

  /// Indexes of constructions whose page never finishes loading.
  final Set<int> loadHangsAt = {};
  int goneOnRunCount = 1;
  final List<RenderProcessCallbacks> renderProcess = [];

  /// `dispose:<index>` for every disposed webview, in order; tests append
  /// `terminate`, `gone` and `release:<id>` for the renderer platform-channel
  /// calls, so the relative order is observable. Each webview's `id` is
  /// `wv<index>`.
  final List<String> events = [];

  HeadlessInAppWebView call({
    URLRequest? initialUrlRequest,
    InAppWebViewInitialData? initialData,
    UnmodifiableListView<UserScript>? initialUserScripts,
    InAppWebViewSettings? initialSettings,
    void Function(InAppWebViewController controller)? onWebViewCreated,
    void Function(InAppWebViewController controller, String? title)?
    onTitleChanged,
    void Function(InAppWebViewController controller, WebUri? url)? onLoadStart,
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
  }) {
    calls++;
    final index = calls - 1;
    policies.add(shouldOverrideUrlLoading);
    final controller = MockWebviewController();
    final handlers = <String, Function>{};
    handlerMaps.add(handlers);
    when(
      () => controller.addJavaScriptHandler(
        handlerName: any(named: 'handlerName'),
        callback: any(named: 'callback'),
      ),
    ).thenAnswer((invocation) {
      handlers[invocation.namedArguments[#handlerName] as String] =
          invocation.namedArguments[#callback] as Function;
    });
    when(
      () => controller.evaluateJavascript(source: any(named: 'source')),
    ).thenAnswer((invocation) async {
      final source = invocation.namedArguments[#source] as String;
      if (source == scriptPageReadyProbe) {
        domProbes++;
        return domReady;
      }
      if (source == cloudflareCheckProbe) {
        if (checkProbeHangs) await Completer<void>().future;
        return checkPages.elementAtOrNull(index) ?? false;
      }
      final callId = RegExp(r'var callId = "([^"]+)"').firstMatch(source);
      final message = reply?.call();
      if (callId != null) callIds.add(callId.group(1)!);
      if (callId != null && message != null) {
        void post() {
          handlers[message.handler]!(
            JavaScriptHandlerFunctionData(
              args: [
                {'callId': callId.group(1), ...message.payload},
              ],
              isMainFrame: true,
              origin: WebUri('https://example.com'),
              requestUrl: WebUri('https://example.com'),
            ),
          );
        }

        if (replyEarly) {
          post();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        } else {
          scheduleMicrotask(post);
        }
      }
      return null;
    });
    final webview = MockHeadlessWebview();
    when(() => webview.id).thenReturn('wv$index');
    when(() => webview.webViewController).thenReturn(controller);
    renderProcess.add((
      controller: controller,
      unresponsive: onRenderProcessUnresponsive,
      gone: onRenderProcessGone,
    ));
    when(() => webview.run()).thenAnswer((_) async {
      onWebViewCreated?.call(controller);
      if (goneOnRun && index < goneOnRunCount) {
        onRenderProcessGone?.call(
          controller,
          RenderProcessGoneDetail(didCrash: false),
        );
        return;
      }
      if (loadHangs || loadHangsAt.contains(index)) return;
      onLoadStart?.call(controller, null);
      for (final isForMainFrame in loadErrors) {
        onReceivedError?.call(
          controller,
          WebResourceRequest(
            url: WebUri('https://x/res'),
            isForMainFrame: isForMainFrame,
          ),
          WebResourceError(
            type: loadErrorType,
            description: 'net::ERR_BLOCKED_BY_ORB',
          ),
        );
      }
      if (loadStopNever) return;
      onLoadStop?.call(controller, null);
    });
    when(() => webview.dispose()).thenAnswer((_) {
      events.add('dispose:$index');
      return disposeHangs ? Completer<void>().future : Future<void>.value();
    });
    when(() => controller.getUrl()).thenAnswer((_) async => currentUrl);
    when(
      () => controller.getTitle(),
    ).thenAnswer((_) async => titles.elementAtOrNull(index) ?? 'Page');
    when(() => controller.getHtml()).thenAnswer((_) async => '<html></html>');
    created.add(webview);
    return webview;
  }
}
