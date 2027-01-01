// Tests for HeadlessWebviewManager's pure helpers and image path:
// handleResolvedImage/handleRejectedImage, htmlCacheKey,
// shouldUseHtmlCache, publishDiscoveredUserAgent, plus
// HeadlessWebviewManager.image and its constructor with a fake LogBox and
// HtmlCacheManager. The script runner has its own suite
// (source_script_runner_test.dart).
// Run: fvm flutter test test/manager/headless_webview_manager_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/src/exception/page_load_exception.dart';
import 'package:core_network/src/manager/headless_webview_manager.dart';
import 'package:core_network/src/manager/request_queue.dart';
import 'package:core_network/src/manager/user_agent_manager.dart';
import 'package:core_network/src/mixin/user_agent_mixin.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    hide Storage;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// The shared headless-webview fake (see test/mock/fake_webview_factory.dart)
// is also used by the manager's image-path suite (issue #217 review).
import '../mock/fake_time.dart';
import '../mock/fake_webview_factory.dart';

class FakeLogBox extends Mock implements LogBox {}

class FakeStorage extends Mock implements Storage {}

class FakeHtmlCacheManager extends Mock implements HtmlCacheManager {}

void main() {
  late FakeLogBox log;

  setUp(() {
    log = FakeLogBox();
    when(() => log.storage).thenReturn(FakeStorage());
  });

  group('handleResolvedImage', () {
    test('completes with error when args is empty', () {
      final completer = Completer<String>();

      handleResolvedImage(
        log,
        completer,
        args: [],
        url: 'https://example.com/image.png',
      );

      expect(completer.future, throwsA(isA<Exception>()));
    });

    test('completes with error when data is not a string', () {
      final completer = Completer<String>();

      handleResolvedImage(
        log,
        completer,
        args: [42],
        url: 'https://example.com/image.png',
      );

      expect(completer.future, throwsA(isA<Exception>()));
    });

    test('completes with error for unsupported extension', () {
      final completer = Completer<String>();

      handleResolvedImage(
        log,
        completer,
        args: ['data:image/tiff;base64,AAAA'],
        url: 'https://example.com/image.tiff',
      );

      expect(completer.future, throwsA(isA<Exception>()));
    });

    test('completes with error, does not throw, for empty data url', () async {
      final completer = Completer<String>();

      // '' splits to a length-1 list, so values[1] used to RangeError
      // inside the JS handler callback.
      handleResolvedImage(
        log,
        completer,
        args: [''],
        url: 'https://example.com/image.png',
      );

      await expectLater(completer.future, throwsA(isA<Exception>()));
    });

    test('completes with error, does not throw, for non-data url string',
        () async {
      final completer = Completer<String>();

      handleResolvedImage(
        log,
        completer,
        args: ['not-a-data-url'],
        url: 'https://example.com/image.png',
      );

      await expectLater(completer.future, throwsA(isA<Exception>()));
    });

    test('completes with the data url for supported extension', () {
      final completer = Completer<String>();
      const data = 'data:image/png;base64,AAAA';

      handleResolvedImage(
        log,
        completer,
        args: [data],
        url: 'https://example.com/image.png',
      );

      expect(completer.future, completion(data));
    });

    // The log keeps its entries in memory, so an image must not be in it
    // (#355).
    for (final (name, data, extra) in [
      (
        'a good image',
        'data:image/png;base64,AAAA',
        {'format': 'png', 'length': 26},
      ),
      (
        'an unsupported format',
        'data:image/tiff;base64,AAAA',
        {'format': 'tiff', 'length': 27},
      ),
      (
        'an answer that is not a text',
        const ['AAAA'],
        {'type': 'List<String>'},
      ),
    ]) {
      test('logs no data of $name', () {
        final logs = MemoryStorage();
        when(() => log.storage).thenReturn(Storage(liveDataStorage: logs));
        final completer = Completer<String>()..future.ignore();

        handleResolvedImage(
          log,
          completer,
          args: [data],
          url: 'https://example.com/image',
        );

        expect(logs.data.whereType<LogEntryModel>().single.extra, {
          'url': 'https://example.com/image',
          ...extra,
        });
      });
    }
  });

  group('handleRejectedImage', () {
    test('completes with error', () {
      final completer = Completer<String>();

      handleRejectedImage(
        log,
        completer,
        args: [Exception('boom')],
        url: 'https://example.com/image.png',
      );

      expect(completer.future, throwsA(isA<Exception>()));
    });
  });

  group('htmlCacheKey', () {
    test('is the bare url when no scripts are injected', () {
      expect(
        htmlCacheKey('https://example.com/page', scripts: const []),
        'https://example.com/page',
      );
    });

    test('includes the scripts so a scripted page never matches a plain one', () {
      final plain = htmlCacheKey('https://example.com/page', scripts: const []);
      final scripted = htmlCacheKey('https://example.com/page', scripts: const [
        'document.title = "x";',
      ]);

      expect(plain, isNot(equals(scripted)));
    });

    test('distinguishes different scripts on the same url', () {
      final a = htmlCacheKey('https://example.com/page', scripts: const [
        'a();',
      ]);
      final b = htmlCacheKey('https://example.com/page', scripts: const [
        'b();',
      ]);

      expect(a, isNot(equals(b)));
    });
  });

  group('shouldUseHtmlCache', () {
    test('is false for bridge-signalled callers (image path)', () {
      expect(
        shouldUseHtmlCache(useCache: true, signalComplete: Future.value('')),
        isFalse,
      );
    });

    test('passes useCache through for document callers', () {
      expect(shouldUseHtmlCache(useCache: true), isTrue);
      expect(shouldUseHtmlCache(useCache: false), isFalse);
    });
  });

  group('HeadlessWebviewManager.image', () {
    testInFakeTime('never reads the HTML cache for bridge-signalled fetches', () async {
      final cache = FakeHtmlCacheManager();
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      final manager = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache,
      );

      // Fire-and-forget: no webview ever loads in a unit test, so the
      // fetch fails at the platform channel — irrelevant here. Only the
      // cache read matters: a bridge-signalled caller resolves from the
      // JS bridge, so consulting (and decoding) the HTML cache first is
      // wasted I/O that must not happen.
      unawaited(
        manager.image('https://example.com/image.png').catchError((_) => ''),
      );

      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      verifyNever(() => cache.getFileFromCache(any()));
    });
  });

  group('HeadlessWebviewManager._fetch teardown (#217)', () {
    const url = 'https://example.com/image.png';

    FakeHtmlCacheManager cache() {
      final cache = FakeHtmlCacheManager();
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      return cache;
    }

    testInFakeTime(
      'a hung native dispose is bounded and cannot poison the image key',
      () async {
        final factory = FakeWebviewFactory()..disposeHangs = true;
        final manager = HeadlessWebviewManager(
          log: log,
          htmlCacheManager: cache(),
          webviewFactory: factory.call,
        );

        // The snapshot times out at 100ms and the native dispose hangs:
        // the old unbounded _disposeWebview held _fetch — and with it the
        // _cImage dedupe key — forever. Now it settles at disposeTimeout.
        await expectLater(
          manager.image(url, timeout: const Duration(milliseconds: 100)),
          throwsA(isA<TimeoutException>()),
        );

        // The key was dropped: the next call starts a fresh fetch instead
        // of awaiting the wedged future forever.
        await expectLater(
          manager.image(url, timeout: const Duration(milliseconds: 100)),
          throwsA(isA<TimeoutException>()),
        );
        expect(factory.calls, 2);
      },
    );

    testInFakeTime('wires renderer-loss into the image page load (#217)', () async {
      final factory = FakeWebviewFactory()..loadHangs = true;
      final manager = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache(),
        webviewFactory: factory.call,
      );

      final fetching = manager.image(url, timeout: const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 150));

      // A renderer death while the page loads fails the fetch at once with
      // the renderer-gone error. On the unwired image path this waits out
      // the whole 3s timeout and surfaces as a TimeoutException instead.
      final renderProcess = factory.renderProcess.single;
      renderProcess.gone!(
        renderProcess.controller,
        RenderProcessGoneDetail(didCrash: false),
      );
      await expectLater(
        fetching,
        throwsA(isNot(isA<TimeoutException>())),
      );

      await manager.dispose();
    });

    testInFakeTime('dispose() clears the tracked webview map (#217)', () async {
      final factory = FakeWebviewFactory();
      final manager = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache(),
        webviewFactory: factory.call,
      );

      final fetching = manager.image(url, timeout: const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(manager.trackedWebviewCount, 1);

      // dispose() untracks each webview through _disposeBounded.
      await manager.dispose();
      expect(manager.trackedWebviewCount, 0);

      await expectLater(fetching, throwsA(anything));
    });
  });

  group('HeadlessWebviewManager.image failures (#264)', () {
    const url = 'https://example.com/image.png';
    const image = 'data:image/png;base64,AQID';
    late FakeWebviewFactory factory;
    late HeadlessWebviewManager manager;

    setUp(() {
      factory = FakeWebviewFactory();
      manager = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: FakeHtmlCacheManager(),
        webviewFactory: factory.call,
      );
    });

    // Posts a bridge message from the page of webview [index].
    void post(int index, String handler, Object? argument) {
      factory.handlerMaps[index][handler]!(
        JavaScriptHandlerFunctionData(
          args: [argument],
          isMainFrame: true,
          origin: WebUri(url),
          requestUrl: WebUri(url),
        ),
      );
    }

    testInFakeTime('a main-frame load error fails the fetch', () async {
      factory
        ..loadErrors = [true]
        ..loadStopNever = true;

      await expectLater(
        manager.image(url, timeout: const Duration(seconds: 3)),
        throwsA(
          isA<PageLoadException>()
              .having((e) => e.url, 'url', url)
              .having(
                (e) => e.description,
                'description',
                'net::ERR_BLOCKED_BY_ORB',
              ),
        ),
      );
      expect(factory.events, ['dispose:0']);
    });

    testInFakeTime('a rejected image that also times out leaves no unhandled '
        'error', () async {
      final unhandled = <Object>[];
      Object? error;

      await runZonedGuarded(() async {
        error = await manager
            .image(url, timeout: const Duration(milliseconds: 100))
            .then<Object?>((_) => null, onError: (Object e) => e);
        post(0, 'reject', 'boom');
        await Future<void>.delayed(const Duration(seconds: 1));
      }, (e, _) => unhandled.add(e));

      expect(error, isA<TimeoutException>());
      expect(unhandled, isEmpty);
    });

    testInFakeTime('a Cloudflare page is retried before the image script '
        'runs', () async {
      factory.titles = ['Just a moment...', 'Page'];

      final fetching = manager.image(url, timeout: const Duration(seconds: 3));
      unawaited(
        Future.doWhile(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return factory.calls < 2;
        }).then((_) => post(1, 'resolved', image)),
      );

      expect(await fetching, image);
      verifyNever(
        () => factory.renderProcess[0].controller.evaluateJavascript(
          source: any(named: 'source', that: contains('toDataURL')),
        ),
      );
      verify(
        () => factory.renderProcess[1].controller.evaluateJavascript(
          source: any(named: 'source', that: contains('toDataURL')),
        ),
      ).called(1);
    });
  });

  group('HeadlessWebviewManager.image waits its turn (#332)', () {
    final uri = Uri.parse('https://cdn.example.com/image.png');

    HeadlessWebviewManager create(
      FakeWebviewFactory factory,
      RequestQueue queue,
    ) {
      factory.loadStopNever = true;
      return HeadlessWebviewManager(
        log: log,
        htmlCacheManager: FakeHtmlCacheManager(),
        webviewFactory: factory.call,
        requestQueue: queue,
      );
    }

    testInFakeTime('an image waits for the running request of its '
        'source', () async {
      final factory = FakeWebviewFactory();
      final queue = RequestQueue();
      final manager = create(factory, queue);
      final leave = await queue.enter(Uri.parse('https://example.com/page'));

      manager
          .image('$uri', timeout: const Duration(milliseconds: 100))
          .ignore();
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(factory.calls, 0);

      leave();
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(factory.calls, greaterThan(0));
    });

    testInFakeTime('a failed image frees its source', () async {
      final queue = RequestQueue();
      final manager = create(FakeWebviewFactory(), queue);

      await expectLater(
        manager.image('$uri', timeout: const Duration(milliseconds: 100)),
        throwsA(isA<TimeoutException>()),
      );

      await queue.enter(uri);
    });
  });

  group('imageScript', () {
    test('rejects bad responses', () {
      final script = imageScript(url: 'https://example.com/image.png');

      expect(script, contains('if (!response.ok) throw'));
      expect(script, contains('if (blob.size === 0) throw'));
    });

    test('sends the reject reason as text', () {
      final script = imageScript(url: 'https://example.com/image.png');

      // A JS Error has no JSON fields: the bridge would deliver it as `{}`.
      expect(script, contains("callHandler('reject', String(e))"));
    });

    test('json-encodes headers as a fetch options object', () {
      final script = imageScript(
        url: 'https://example.com/image.png',
        headers: {'Referer': 'https://example.com/'},
      );

      expect(script, contains('"headers":{"Referer":"https://example.com/"}'));
      // No Dart Map.toString() artifact (unquoted key, unquoted value).
      expect(script, isNot(contains('{Referer:')));
    });

    test('emits no fetch options when headers are null', () {
      final script = imageScript(url: 'https://example.com/image.png');

      expect(script, contains('fetch(url)'));
      expect(script, isNot(contains('{headers')));
    });

    test('emits the url as a double-quoted json literal', () {
      final script = imageScript(url: 'https://example.com/image.png');

      expect(script, contains('toDataURL("https://example.com/image.png")'));
    });

    test('escapes quotes, backslashes and newlines in the url', () {
      const url = "https://example.com/a'b\\c\nd.png";
      final script = imageScript(url: url);

      expect(script, contains('toDataURL(${jsonEncode(url)})'));
    });

    test('escapes u2028/u2029 in header values', () {
      // Built programmatically so this source never carries a raw U+2028 or
      // a decodable \uXXXX escape (see the CLAUDE.md lesson from #115).
      final separator = String.fromCharCode(0x2028);
      final escaped = '${String.fromCharCode(0x5c)}u2028';
      final script = imageScript(
        url: 'https://example.com/image.png',
        headers: {'X-Test': 'a${separator}b'},
      );

      expect(script, contains(escaped));
      expect(script.contains(separator), isFalse);
    });
  });

  group('publishDiscoveredUserAgent', () {
    testInFakeTime('publishes a non-empty UA and reports true', () async {
      final manager = UserAgentManager(log: log);

      final published = await publishDiscoveredUserAgent(
        manager: manager,
        getUA: () async => 'RealPlatform/UA',
        log: log,
      );

      expect(published, isTrue);
      expect(manager.current, 'RealPlatform/UA');
    });

    testInFakeTime('does not publish an empty UA and reports false', () async {
      final manager = UserAgentManager(log: log);

      final published = await publishDiscoveredUserAgent(
        manager: manager,
        getUA: () async => '   ',
        log: log,
      );

      expect(published, isFalse);
      expect(manager.current, UserAgentMixin.staticUserAgent);
    });

    testInFakeTime('does not publish a null UA and reports false', () async {
      final manager = UserAgentManager(log: log);

      final published = await publishDiscoveredUserAgent(
        manager: manager,
        getUA: () async => null,
        log: log,
      );

      expect(published, isFalse);
      expect(manager.current, UserAgentMixin.staticUserAgent);
    });

    testInFakeTime('swallows getUA errors and reports false', () async {
      final manager = UserAgentManager(log: log);

      final published = await publishDiscoveredUserAgent(
        manager: manager,
        getUA: () => throw Exception('no webview'),
        log: log,
      );

      expect(published, isFalse);
      expect(manager.current, UserAgentMixin.staticUserAgent);
    });
  });

  group('HeadlessWebviewManager constructor', () {
    test('accepts an optional userAgentManager', () {
      final cache = FakeHtmlCacheManager();
      final manager = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache,
        userAgentManager: UserAgentManager(log: log),
      );

      expect(manager, isA<HeadlessWebviewManager>());
    });
  });
}
