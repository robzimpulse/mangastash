/// Tests for the JS source script runner in [HeadlessWebviewManager]
/// (`RunSourceScriptUseCase`): the JSON result cache key, cache hits that
/// never build a webview, `captureHtml` bypassing the cache, prefix eviction,
/// and recovery of the warm blank webview after a timeout.
///
/// Purpose: pins the runner behaviour that does not need a real platform
/// webview. Webviews are produced by an injected factory, so the tests can
/// count constructions and hand out fakes whose scripts never answer.
/// Usage: `fvm flutter test test/manager/source_script_runner_test.dart`
/// from module/core/core_network.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/src/exception/cloudflare_challenge_exception.dart';
import 'package:core_network/src/manager/headless_webview_manager.dart';
import 'package:core_network/src/script/source_script_exception.dart';
import 'package:core_network/src/usecase/run_source_script_use_case.dart';
import 'package:core_storage/core_storage.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../mock/fake_time.dart';
import '../mock/fake_webview_factory.dart';

class MockLogBox extends Mock implements analytics.LogBox {}

class MockHtmlCacheManager extends Mock implements HtmlCacheManager {}

/// Channel on which the manager releases webviews and stops the renderer of
/// Android (`MainActivity.kt`).
const _rendererChannel = MethodChannel(
  'com.robzimpulse.mangastash/webview_renderer',
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late MockLogBox log;
  late MockHtmlCacheManager cache;
  late FakeWebviewFactory factory;
  late HeadlessWebviewManager manager;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(Duration.zero);
    dynamic callback(List<dynamic> _) => null;
    registerFallbackValue(callback);
  });

  setUp(() {
    // Without an answer, each dispose waits out its limit on the fake clock.
    messenger.setMockMethodCallHandler(_rendererChannel, (_) async => null);
    addTearDown(
      () => messenger.setMockMethodCallHandler(_rendererChannel, null),
    );
    log = MockLogBox();
    // LogBox.log and inAppWebviewObserver are extensions that write to
    // storage, so a real in-memory Storage is required (see CLAUDE.md).
    when(
      () => log.storage,
    ).thenReturn(analytics.Storage(liveDataStorage: analytics.MemoryStorage()));
    cache = MockHtmlCacheManager();
    factory = FakeWebviewFactory();
    manager = HeadlessWebviewManager(
      log: log,
      htmlCacheManager: cache,
      webviewFactory: factory.call,
      loadSourceCtx: () async => '/*ctx*/',
    );
  });

  group('sourceScriptCacheKey', () {
    test('is stable and follows script|url|function|sha1 shape', () {
      String key() => sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: 'const source = {};',
        searchTerm: 'abc',
      );

      final expectedHash = sha1.convert([
        ...utf8.encode('const source = {};'),
        0,
        ...utf8.encode('abc'),
      ]);
      expect(key(), 'script|https://x/p|search|$expectedHash');
      expect(key(), key());
    });

    test('changes when the code changes', () {
      final a = sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: 'a',
      );
      final b = sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: 'b',
      );
      expect(a, isNot(b));
    });

    test('changes when the search term changes', () {
      final a = sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: 'a',
        searchTerm: 'one',
      );
      final b = sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: 'a',
        searchTerm: 'two',
      );
      expect(a, isNot(b));
    });
  });

  group('runOnPage cache', () {
    testInFakeTime('a cache hit returns the decoded value without a webview', () async {
      const code = 'const source = {search: () => ({items: []})};';
      final key = sourceScriptCacheKey(
        url: 'https://x/p',
        function: 'search',
        code: code,
      );
      final file = await MemoryCacheSystem().createFile('hit.json');
      await file.writeAsString('{"items":[]}');
      when(() => cache.getFileFromCache(key)).thenAnswer(
        (_) async => FileInfo(
          file,
          FileSource.Cache,
          DateTime.now().add(const Duration(minutes: 30)),
          key,
        ),
      );

      final result = await manager.runOnPage(
        url: 'https://x/p',
        code: code,
        function: 'search',
        baseUrl: 'https://x',
      );

      expect(result.value, {'items': []});
      expect(result.fromCache, isTrue);
      expect(result.html, isNull);
      expect(factory.calls, 0);
    });

    testInFakeTime('captureHtml never reads the cache', () async {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);

      // The fake page never answers the script, so the run times out; only
      // the cache interaction matters here.
      await expectLater(
        manager.runOnPage(
          url: 'https://x/p',
          code: 'const source = {};',
          function: 'search',
          baseUrl: 'https://x',
          captureHtml: true,
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.timedOut, 'timedOut', isTrue)
              // No snapshot of a page that never answered: it may still be
              // spinning and would cost another full budget.
              .having((e) => e.html, 'html', isNull),
        ),
      );

      verifyNever(() => cache.getFileFromCache(any()));
      expect(factory.calls, 1);
      verify(() => factory.created.single.dispose()).called(1);
    });
  });

  group('runOnPage bridge', () {
    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));
    });

    testInFakeTime('decodes the result, caches it as json and disposes', () async {
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '{"items":[1]}'});
      const code = 'const source = {};';

      final result = await manager.runOnPage(
        url: 'https://x/p',
        code: code,
        function: 'search',
        baseUrl: 'https://x',
        searchTerm: 'q',
      );

      expect(result.value, {
        'items': [1],
      });
      expect(result.fromCache, isFalse);
      expect(result.html, isNull);
      verify(
        () => cache.putFile(
          sourceScriptCacheKey(
            url: 'https://x/p',
            function: 'search',
            code: code,
            searchTerm: 'q',
          ),
          utf8.encode('{"items":[1]}'),
          fileExtension: 'json',
          maxAge: const Duration(minutes: 30),
        ),
      ).called(1);
      verify(() => factory.created.single.dispose()).called(1);
    });

    testInFakeTime('captureHtml attaches the page html and skips the cache', () async {
      factory.reply = () => (handler: 'sourceResult', payload: {'value': '[]'});

      final result = await manager.runOnPage(
        url: 'https://x/p',
        code: 'const source = {};',
        function: 'images',
        baseUrl: 'https://x',
        captureHtml: true,
      );

      expect(result.value, []);
      expect(result.html, '<html></html>');
      verifyNever(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      );
    });

    testInFakeTime('sourceError maps message and script line, disposes', () async {
      factory.reply =
          () => (
            handler: 'sourceError',
            payload: {
              'message': 'boom',
              'stack':
                  'search@mangastash-source.js:3:7\nglobal code@about:blank',
            },
          );

      await expectLater(
        manager.runOnPage(
          url: 'https://x/p',
          code: 'const source = {};',
          function: 'search',
          baseUrl: 'https://x',
        ),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.message, 'message', 'boom')
              .having((e) => e.line, 'line', 3)
              .having((e) => e.column, 'column', 7)
              // The raw stack rides along for the fix prompt.
              .having(
                (e) => e.stack,
                'stack',
                'search@mangastash-source.js:3:7\nglobal code@about:blank',
              )
              .having((e) => e.url, 'url', 'https://x/p')
              .having((e) => e.timedOut, 'timedOut', isFalse)
              .having((e) => e.html, 'html', isNull),
        ),
      );
      verify(() => factory.created.single.dispose()).called(1);
    });
  });

  group('sourceError line fallback (WebKit, issue #115)', () {
    Future<SourceScriptException> failWith(Map<String, Object?> payload) async {
      factory.reply = () => (handler: 'sourceError', payload: payload);
      final error = await manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
          )
          .then<Object?>((_) => null, onError: (Object e) => e);
      return error as SourceScriptException;
    }

    testInFakeTime('a stack without a location falls back to the posted line', () async {
      final error = await failWith({
        'message': "Can't find variable: notDefinedFn",
        'stack': 'search@\nglobal code@',
        'line': 61,
        'column': 17,
      });

      expect(error.line, 61);
      expect(error.column, 17);
    });

    testInFakeTime('a numeric double from the bridge is accepted', () async {
      final error = await failWith({
        'message': 'boom',
        'stack': '',
        'line': 4.0,
        'column': 9.0,
      });

      expect(error.line, 4);
      expect(error.column, 9);
      // An empty stack (a harness-raised error) is stored as absent, so the
      // fix prompt does not render an empty stack section.
      expect(error.stack, isNull);
    });

    testInFakeTime('the stack location wins over the posted line', () async {
      final error = await failWith({
        'message': 'boom',
        'stack': 'search@mangastash-source.js:3:7',
        'line': 99,
        'column': 99,
      });

      expect(error.line, 3);
      expect(error.column, 7);
    });

    testInFakeTime('a fromHarness error reports no line, even with a stack frame', () async {
      // Chromium keeps the async awaiting script frame in the stack of a
      // ctx-helper error (waitFor timeout); iOS has none. The flag makes
      // both platforms agree: no script line for harness-raised errors.
      final error = await failWith({
        'message': 'waitFor timed out: .x',
        'stack':
            'Error: waitFor timed out\n    at async Object.images '
            '(mangastash-source.js:167:7)',
        'line': 167,
        'column': 7,
        'fromHarness': true,
      });

      expect(error.message, 'waitFor timed out: .x');
      expect(error.line, isNull);
      expect(error.column, isNull);
    });

    testInFakeTime('fromHarness: false keeps the stack location', () async {
      final error = await failWith({
        'message': 'boom',
        'stack': 'search@mangastash-source.js:3:7',
        'fromHarness': false,
      });

      expect(error.line, 3);
      expect(error.column, 7);
    });

    testInFakeTime('no location anywhere leaves the line empty', () async {
      final error = await failWith({'message': 'boom', 'stack': ''});

      expect(error.line, isNull);
      expect(error.column, isNull);
    });
  });

  group('runOnPage timeout', () {
    testInFakeTime('throws a timed-out SourceScriptException and disposes', () async {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);

      final error = await manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SourceScriptException>());
      final exception = error as SourceScriptException;
      expect(exception.timedOut, isTrue);
      expect(exception.function, 'search');
      expect(exception.url, 'https://x/p');
      expect(exception.message, 'search timed out after 0.05s');
      // The page loaded and the script itself hung: a script fault.
      expect(exception.loadFailed, isFalse);
      verify(() => factory.created.single.dispose()).called(1);
      verifyNever(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      );
    });
  });

  group('runOnPage page-load timeout (Android, issue #115)', () {
    // A slow first load used to surface as a raw TimeoutException without the
    // function or URL, so the Fix source / recrawl logic and the error UI had
    // nothing to work with.
    testInFakeTime('a page that never finishes loading is a timed-out '
        'SourceScriptException naming function and url', () async {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      factory.loadHangs = true;

      final error = await manager
          .runOnPage(
            url: 'https://x/chapter',
            code: 'const source = {};',
            function: 'images',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SourceScriptException>());
      final exception = error as SourceScriptException;
      expect(exception.timedOut, isTrue);
      expect(exception.function, 'images');
      expect(exception.url, 'https://x/chapter');
      expect(
        exception.message,
        'images timed out loading the page after 0.05s',
      );
      // The script never ran: not a script fault (no "Fix source").
      expect(exception.loadFailed, isTrue);
      verify(() => factory.created.single.dispose()).called(1);
    });
  });

  group('runOnPage DOM-ready gate (iOS reliability, issue #115)', () {
    // The browser `load` event waits for every image and script; a Weeb
    // Central chapter list (806 eager images) took 27s on an iOS simulator,
    // so script pages must not wait for it.
    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '[1]'});
    });

    testInFakeTime('runs the script once the DOM is ready, without the load '
        'event', () async {
      factory.loadStopNever = true;
      factory.domReady = true;

      final result = await manager.runOnPage(
        url: 'https://x/full-chapter-list',
        code: 'const source = {};',
        function: 'chapters',
        baseUrl: 'https://x',
        timeout: const Duration(seconds: 5),
      );

      expect(result.value, [1]);
      expect(factory.domProbes, greaterThan(0));
    });

    testInFakeTime('a DOM that never becomes ready times out as a load '
        'failure', () async {
      factory.loadStopNever = true;
      factory.domReady = false;

      final error = await manager
          .runOnPage(
            url: 'https://x/full-chapter-list',
            code: 'const source = {};',
            function: 'chapters',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 500),
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(
        error,
        isA<SourceScriptException>()
            .having((e) => e.loadFailed, 'loadFailed', isTrue)
            .having((e) => e.timedOut, 'timedOut', isTrue)
            .having(
              (e) => e.message,
              'message',
              'chapters timed out loading the page after 0.5s',
            ),
      );
      expect(factory.domProbes, greaterThan(0));
    });

    testInFakeTime('the load event still releases the gate', () async {
      factory.domReady = false;

      final result = await manager.runOnPage(
        url: 'https://x/p',
        code: 'const source = {};',
        function: 'search',
        baseUrl: 'https://x',
        timeout: const Duration(seconds: 5),
      );

      expect(result.value, [1]);
    });
  });

  group('runOnPage translated check page (issue #360)', () {
    // Cloudflare shows the title of its check page in the language of the
    // phone, so an English title is not enough to recognise it.
    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '[1]'});
      factory.titles = ['Un instant…', 'Un instant…'];
    });

    Future<ScriptRunResult> run() => manager.runOnPage(
      url: 'https://x/p',
      code: 'const source = {};',
      function: 'search',
      baseUrl: 'https://x',
    );

    testInFakeTime('never runs the script on a check page', () async {
      factory.checkPages = [true, true];

      await expectLater(run(), throwsA(isA<CloudflareChallengeException>()));

      expect(factory.calls, 2);
      expect(factory.callIds, isEmpty);
    });

    testInFakeTime('runs the script when the retry gets the page', () async {
      factory.checkPages = [true, false];

      expect((await run()).value, [1]);
      expect(factory.calls, 2);
      expect(factory.callIds, hasLength(1));
    });

    testInFakeTime('runs the script on a page with such a title', () async {
      expect((await run()).value, [1]);
      expect(factory.calls, 1);
    });
  });

  group('runOnPage load errors (issue #242)', () {
    // Chromium reports an error for EVERY failed resource. Manhua Plus's
    // <head> stylesheet `fonts.googleapis.com/css2?family&ver=6.9.1` fails
    // with net::ERR_BLOCKED_BY_ORB, which used to release the load gate on a
    // page parsed only 25 KB of 170 KB deep, so the script saw no cards.
    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '[1]'});
      factory.loadStopNever = true;
      factory.domReady = false;
    });

    Future<ScriptRunResult> run({
      Duration timeout = const Duration(milliseconds: 200),
    }) => manager.runOnPage(
      url: 'https://x/p',
      code: 'const source = {};',
      function: 'search',
      baseUrl: 'https://x',
      timeout: timeout,
    );

    testInFakeTime('a subresource error does not start the script before the DOM is '
        'parsed', () async {
      factory.loadErrors = [false];

      final error = await run().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );

      expect(
        error,
        isA<SourceScriptException>()
            .having((e) => e.loadFailed, 'loadFailed', isTrue)
            .having(
              (e) => e.message,
              'message',
              'search timed out loading the page after 0.2s',
            ),
      );
      expect(factory.callIds, isEmpty);
    });

    Future<void> expectLoadFailure() async {
      final stopwatch = clock.stopwatch()..start();

      final error = await run(
        timeout: const Duration(seconds: 5),
      ).then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );

      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(
        error,
        isA<SourceScriptException>()
            .having((e) => e.loadFailed, 'loadFailed', isTrue)
            .having((e) => e.timedOut, 'timedOut', isFalse)
            .having((e) => e.url, 'url', 'https://x/p')
            .having(
              (e) => e.message,
              'message',
              'search could not load the page: net::ERR_BLOCKED_BY_ORB',
            ),
      );
      expect(factory.callIds, isEmpty);
      verifyNever(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      );
    }

    testInFakeTime('a main-frame load error fails the load', () async {
      factory.loadErrors = [true];

      await expectLoadFailure();
    });

    testInFakeTime('a load error with unknown frame fails the load', () async {
      factory.loadErrors = [null];

      await expectLoadFailure();
    });

    // The page was replaced or handed over, not broken: it can still load.
    for (final type in [
      WebResourceErrorType.CANCELLED,
      WebResourceErrorType.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE,
    ]) {
      testInFakeTime('$type is ignored', () async {
        factory.loadErrors = [true];
        factory.loadErrorType = type;
        factory.domReady = true;

        final result = await run();

        expect(result.value, [1]);
        expect(factory.callIds, hasLength(1));
      });
    }

    test('UNKNOWN is ignored on iOS and macOS only', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      bool ignored(TargetPlatform platform) {
        debugDefaultTargetPlatformOverride = platform;
        return isIgnoredMainFrameError(WebResourceErrorType.UNKNOWN);
      }

      expect(ignored(TargetPlatform.iOS), isTrue);
      expect(ignored(TargetPlatform.macOS), isTrue);
      expect(ignored(TargetPlatform.android), isFalse);
    });
  });

  group('script call bridge', () {
    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
    });

    testInFakeTime('call ids are unguessable (secure random, not a counter)', () async {
      for (var i = 0; i < 2; i++) {
        await expectLater(
          manager.runOnBlank(
            code: 'const source = {};',
            function: 'searchUrl',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 30),
          ),
          throwsA(isA<SourceScriptException>()),
        );
      }

      expect(factory.callIds, hasLength(2));
      expect(factory.callIds.toSet(), hasLength(2));
      for (final id in factory.callIds) {
        expect(id, matches(RegExp(r'^call-[0-9a-f]{32}$')));
      }
    });

    testInFakeTime('a webview cannot settle a call another webview owns', () async {
      final blank = manager
          .runOnBlank(
            code: 'const source = {};',
            function: 'searchUrl',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 300),
          )
          .then<Object?>((v) => v, onError: (Object e) => e);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final page = manager
          .runOnPage(
            url: 'https://evil/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://evil',
            timeout: const Duration(milliseconds: 300),
          )
          .then<Object?>((v) => v, onError: (Object e) => e);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(factory.callIds, isNotEmpty);

      // The page webview (index 1) forges a result for the blank call.
      factory.handlerMaps[1]['sourceResult']!(
        JavaScriptHandlerFunctionData(
          args: [
            {'callId': factory.callIds.first, 'value': '"forged"'},
          ],
          isMainFrame: true,
          origin: WebUri('https://evil'),
          requestUrl: WebUri('https://evil'),
        ),
      );

      final blankResult = await blank;
      expect(blankResult, isA<SourceScriptException>());
      expect((blankResult as SourceScriptException).timedOut, isTrue);
      await page;
    });
  });

  group('runOnPage captureHtml after a timeout', () {
    testInFakeTime('does not wait for a second budget to snapshot a spinning page',
        () async {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);

      final error = await manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
            captureHtml: true,
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<SourceScriptException>());
      expect((error as SourceScriptException).timedOut, isTrue);
      expect(error.html, isNull);
      verifyNever(() => factory.renderProcess[0].controller.getHtml());
    });
  });

  group('evict', () {
    testInFakeTime('removes only the keys for the given url', () async {
      when(() => cache.keys).thenAnswer(
        (_) async => {
          'script|https://x/p|search|a',
          'script|https://x/q|search|b',
          'https://x/p',
        },
      );
      when(() => cache.removeFile(any())).thenAnswer((_) async {});

      await manager.evict(url: 'https://x/p');

      verify(() => cache.removeFile('script|https://x/p|search|a')).called(1);
      verifyNever(() => cache.removeFile('script|https://x/q|search|b'));
      verifyNever(() => cache.removeFile('https://x/p'));
    });
  });

  group('runOnBlank', () {
    testInFakeTime('a timed-out warm webview is replaced on the next call', () async {
      Future<Object?> run() => manager.runOnBlank(
        code: 'const source = {};',
        function: 'searchUrl',
        baseUrl: 'https://x',
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(
        run(),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.timedOut, 'timedOut', isTrue)
              .having((e) => e.function, 'function', 'searchUrl'),
        ),
      );
      verify(() => factory.created.first.dispose()).called(1);

      await expectLater(run(), throwsA(isA<SourceScriptException>()));
      expect(factory.calls, 2);
    });

    testInFakeTime('a load error of the blank page fails at once and is not '
        'a script fault (issue #379)', () async {
      factory.loadErrors = [true];
      factory.loadStopNever = true;
      final stopwatch = clock.stopwatch()..start();

      final error = await manager
          .runOnBlank(
            code: 'const source = {};',
            function: 'searchUrl',
            baseUrl: 'https://x',
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(
        error,
        isA<SourceScriptException>()
            .having((e) => e.loadFailed, 'loadFailed', isTrue)
            .having((e) => e.timedOut, 'timedOut', isFalse)
            .having(
              (e) => e.message,
              'message',
              'searchUrl could not start the script runner '
                  '(net::ERR_BLOCKED_BY_ORB)',
            ),
      );
      expect(factory.callIds, isEmpty);
      verify(() => factory.created.single.dispose()).called(1);
    });

    testInFakeTime('rebuilds the blank webview after every call, throw or not', () async {
      Future<Object?> run() => manager.runOnBlank(
        code: 'const source = {};',
        function: 'searchUrl',
        baseUrl: 'https://x',
        args: [
          {'page': 1},
        ],
      );

      factory.reply =
          () => (
            handler: 'sourceResult',
            payload: {'value': '"https://x/browse?page=1"'},
          );
      expect(await run(), 'https://x/browse?page=1');

      factory.reply =
          () => (
            handler: 'sourceError',
            payload: {'message': 'bad', 'stack': ''},
          );
      await expectLater(
        run(),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.message, 'message', 'bad')
              .having((e) => e.line, 'line', isNull),
        ),
      );

      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': 'null'});
      expect(await run(), isNull);

      // No page survives a script call: a user script can poison shared
      // globals (Object.prototype, JSON, Promise) or navigate/data:-persist
      // markup, and the NEXT call's harness must never run against it
      // (review on #194). Three calls, three webviews, every one of them
      // disposed before its call returned.
      expect(factory.calls, 3);
      verify(() => factory.created[0].dispose()).called(1);
      verify(() => factory.created[1].dispose()).called(1);
      verify(() => factory.created[2].dispose()).called(1);
    });

    testInFakeTime('registers only the sourceResult/sourceError handlers', () async {
      await expectLater(
        manager.runOnBlank(
          code: 'const source = {};',
          function: 'searchUrl',
          baseUrl: 'https://x',
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<SourceScriptException>()),
      );

      final controller =
          factory.created.single.webViewController! as MockWebviewController;
      final names =
          verify(
            () => controller.addJavaScriptHandler(
              handlerName: captureAny(named: 'handlerName'),
              callback: any(named: 'callback'),
            ),
          ).captured;
      expect(names, unorderedEquals(['sourceResult', 'sourceError']));
    });

    testInFakeTime('loads the source ctx asset only once', () async {
      var loads = 0;
      final counting = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache,
        webviewFactory: factory.call,
        loadSourceCtx: () async {
          loads++;
          return '/*ctx*/';
        },
      );
      for (var i = 0; i < 2; i++) {
        await expectLater(
          counting.runOnBlank(
            code: 'const source = {};',
            function: 'searchUrl',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(isA<SourceScriptException>()),
        );
      }
      expect(loads, 1);
    });
  });

  group('bridge reply before evaluateJavascript returns', () {
    setUp(() {
      factory.replyEarly = true;
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));
    });

    // Without a listener on the call's completer, an early sourceError is an
    // uncaught async error (fatal in the app); flutter_test fails the test.
    testInFakeTime('an early sourceError on a blank run is a normal failure', () async {
      factory.reply =
          () => (
            handler: 'sourceError',
            payload: {'message': 'early', 'stack': ''},
          );
      await expectLater(
        manager.runOnBlank(
          code: 'const source = {};',
          function: 'searchUrl',
          baseUrl: 'https://x',
        ),
        throwsA(
          isA<SourceScriptException>().having(
            (e) => e.message,
            'message',
            'early',
          ),
        ),
      );
    });

    testInFakeTime('an early sourceError on a page run is a normal failure', () async {
      factory.reply =
          () => (
            handler: 'sourceError',
            payload: {'message': 'early', 'stack': ''},
          );
      await expectLater(
        manager.runOnPage(
          url: 'https://x/p',
          code: 'const source = {};',
          function: 'search',
          baseUrl: 'https://x',
        ),
        throwsA(isA<SourceScriptException>()),
      );
    });

    testInFakeTime('an early sourceResult is still returned', () async {
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '"https://x/a"'});
      expect(
        await manager.runOnBlank(
          code: 'const source = {};',
          function: 'searchUrl',
          baseUrl: 'https://x',
        ),
        'https://x/a',
      );
    });
  });

  group('warm blank navigation', () {
    Future<Object?> run() => manager.runOnBlank(
      code: 'const source = {};',
      function: 'searchUrl',
      baseUrl: 'https://x',
    );

    setUp(() {
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '"https://x/a"'});
    });

    testInFakeTime('cancels every navigation except the initial blank load', () async {
      await run();

      final policy = factory.policies.single;
      expect(policy, isNotNull);
      Future<NavigationActionPolicy?> decide(String url) => policy!(
        MockWebviewController(),
        NavigationAction(
          request: URLRequest(url: WebUri(url)),
          isForMainFrame: true,
        ),
      );
      expect(await decide('about:blank'), NavigationActionPolicy.ALLOW);
      // A data: URL is markup a script chose, not the blank page — it must
      // not be able to persist attacker content in the warm webview (review
      // on #194).
      expect(
        await decide('data:text/html,<h1>hi</h1>'),
        NavigationActionPolicy.CANCEL,
      );
      expect(await decide('https://elsewhere/'), NavigationActionPolicy.CANCEL);
      expect(await decide('https://x/a'), NavigationActionPolicy.CANCEL);
    });

    testInFakeTime('a webview that left the blank page is still discarded', () async {
      // Discarding is now unconditional (no page survives a script call, see
      // runOnBlank), so a navigated-away webview is disposed like any other;
      // this pins the navigated case end-to-end.
      factory.currentUrl = WebUri('https://elsewhere/');
      expect(await run(), 'https://x/a');
      verify(() => factory.created.first.dispose()).called(1);

      factory.currentUrl = WebUri('about:blank');
      expect(await run(), 'https://x/a');
      expect(factory.calls, 2);
      verify(() => factory.created.last.dispose()).called(1);
    });

    testInFakeTime('a page load timeout is a timed-out SourceScriptException', () async {
      factory.loadHangs = true;
      await expectLater(
        manager.runOnBlank(
          code: 'const source = {};',
          function: 'searchUrl',
          baseUrl: 'https://x',
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.timedOut, 'timedOut', isTrue)
              .having((e) => e.function, 'function', 'searchUrl')
              // Not "searchUrl timed out": the script never ran (offline
              // devices hit this), so it must not read like a script fault.
              .having(
                (e) => e.message,
                'message',
                'searchUrl could not start the script runner '
                    '(blank page did not load after 0.05s)',
              )
              .having((e) => e.loadFailed, 'loadFailed', isTrue),
        ),
      );
      verify(() => factory.created.single.dispose()).called(1);
    });
  });

  group('Android render-process recovery (runaway script, issue #115)', () {
    // On Android every WebView of the app shares one renderer process, so a
    // `while(true){}` keeps spinning after the webview is disposed and every
    // later call times out. The platform answer is to terminate the renderer
    // when it reports itself unresponsive and to handle its death
    // (onRenderProcessGone) instead of crashing the app.
    Future<Object?> blankRun({Duration? timeout}) => manager.runOnBlank(
      code: 'const source = {};',
      function: 'searchUrl',
      baseUrl: 'https://x',
      timeout: timeout ?? const Duration(milliseconds: 100),
    );

    Future<WebViewRenderProcessAction?> reportUnresponsive(int index) {
      final callbacks = factory.renderProcess[index];
      return callbacks.unresponsive!(callbacks.controller, null);
    }

    setUp(() {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
    });

    testInFakeTime('the warm blank webview registers both callbacks', () async {
      await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

      final callbacks = factory.renderProcess.single;
      expect(callbacks.unresponsive, isNotNull);
      expect(callbacks.gone, isNotNull);
    });

    testInFakeTime('a replacement created after a timeout has the callbacks too', () async {
      await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));
      await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

      expect(factory.renderProcess, hasLength(2));
      for (final callbacks in factory.renderProcess) {
        expect(callbacks.unresponsive, isNotNull);
        expect(callbacks.gone, isNotNull);
      }
    });

    testInFakeTime('an unresponsive blank renderer is terminated', () async {
      final run = blankRun(timeout: const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        await reportUnresponsive(0),
        WebViewRenderProcessAction.TERMINATE,
      );
      // Gone arrives next; it must fail the pending call right away.
      factory.renderProcess[0].gone!(
        factory.renderProcess[0].controller,
        RenderProcessGoneDetail(didCrash: false),
      );
      await expectLater(
        run,
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.timedOut, 'timedOut', isTrue)
              .having((e) => e.function, 'function', 'searchUrl')
              .having((e) => e.message, 'message', contains('renderer')),
        ),
      );
    });

    testInFakeTime('a page run is terminated only once its script is running', () async {
      final run = manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 300),
          )
          .then<Object?>((_) => null, onError: (Object e) => e);
      // The fake page has loaded; the harness is evaluated after getTitle.
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(factory.renderProcess, hasLength(1));
      expect(
        await reportUnresponsive(0),
        WebViewRenderProcessAction.TERMINATE,
      );
      expect(await run, isA<SourceScriptException>());
    });

    testInFakeTime('a page still loading is never terminated (heavy pages)', () async {
      factory.loadHangs = true;
      final run = manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 100),
          )
          .then<Object?>((_) => null, onError: (Object e) => e);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(await reportUnresponsive(0), isNull);
      await run;
    });

    testInFakeTime('a renderer that dies discards the warm blank webview', () async {
      factory.reply = () => (handler: 'sourceResult', payload: {'value': '1'});
      expect(await blankRun(), 1);
      expect(factory.calls, 1);

      factory.renderProcess[0].gone!(
        factory.renderProcess[0].controller,
        RenderProcessGoneDetail(didCrash: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(await blankRun(), 1);
      expect(factory.calls, 2);
      verify(() => factory.created[0].dispose()).called(1);
    });

    testInFakeTime('a renderer that dies while the blank page loads is retried '
        'once on a fresh webview', () async {
      factory.reply = () => (handler: 'sourceResult', payload: {'value': '1'});
      factory.goneOnRun = true;

      expect(await blankRun(), 1);

      expect(factory.calls, 2);
      verify(() => factory.created[0].dispose()).called(1);
    });

    // Chromium's hang monitor needs input events, which a headless webview
    // never gets, so onRenderProcessUnresponsive is not delivered for a
    // script spinning in one (observed on WebView 109, API 33: the renderer
    // kept burning 100% CPU for minutes, and neither input nudges nor
    // chrome://kill navigations stopped it). The plugin has no terminate
    // call either, so MainActivity exposes WebView.getWebViewRenderProcess()
    // .terminate() on a platform channel and the manager calls it whenever a
    // script run times out.
    group('explicit renderer termination (Android)', () {
      var terminateFails = false;
      var releaseFails = false;
      // A real terminate makes Chromium report onRenderProcessGone to every
      // webview still attached, about 100 ms after the call returns (issue
      // #241, API 35 emulator).
      var goneOnTerminate = true;
      // How long after a terminate the gone report arrives.
      var goneDelay = const Duration(milliseconds: 30);
      // A real second terminate finds the renderer already dead: it returns
      // false and reports nothing.
      var onlyFirstTerminateKills = false;
      var terminates = 0;
      // How long the first terminate call takes to return.
      var terminateDelay = Duration.zero;
      // The terminate call finds no renderer: it returns false and nothing
      // is reported.
      var terminateKillsNothing = false;
      // Holds every release call (after it was recorded) until completed.
      Completer<void>? releaseGate;
      // Pending gone reports, cancelled after each test so none leaks into
      // the next test's factory.
      final goneTimers = <Timer>[];

      setUp(() {
        terminateFails = false;
        releaseFails = false;
        goneOnTerminate = true;
        goneDelay = const Duration(milliseconds: 30);
        onlyFirstTerminateKills = false;
        terminates = 0;
        terminateDelay = Duration.zero;
        terminateKillsNothing = false;
        releaseGate = null;
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        messenger.setMockMethodCallHandler(_rendererChannel, (call) async {
          if (call.method == 'release') {
            final id = (call.arguments as Map)['id'];
            factory.events.add('release:$id');
            if (releaseFails) throw PlatformException(code: 'boom');
            await releaseGate?.future;
            return null;
          }
          factory.events.add(call.method);
          if (terminateFails) throw PlatformException(code: 'boom');
          terminates++;
          if (onlyFirstTerminateKills && terminates > 1) return false;
          if (goneOnTerminate && !terminateKillsNothing) {
            final events = factory.events;
            final callbacksList = factory.renderProcess;
            goneTimers.add(Timer(goneDelay, () {
              events.add('gone');
              for (var i = 0; i < callbacksList.length; i++) {
                if (events.contains('dispose:$i')) continue;
                final callbacks = callbacksList[i];
                callbacks.gone?.call(
                  callbacks.controller,
                  RenderProcessGoneDetail(didCrash: false),
                );
              }
            }));
          }
          await Future<void>.delayed(terminateDelay);
          return !terminateKillsNothing;
        });
      });
      tearDown(() {
        for (final timer in goneTimers) {
          timer.cancel();
        }
        goneTimers.clear();
        debugDefaultTargetPlatformOverride = null;
      });

      testInFakeTime('a timed-out blank call terminates the renderer, then disposes',
          () async {
        await expectLater(
          blankRun(),
          throwsA(
            isA<SourceScriptException>().having(
              (e) => e.timedOut,
              'timedOut',
              isTrue,
            ),
          ),
        );

        expect(
          factory.events,
          ['terminate', 'gone', 'release:wv0', 'dispose:0'],
        );
      });

      testInFakeTime('a timed-out page script terminates the renderer', () async {
        await expectLater(
          manager.runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(isA<SourceScriptException>()),
        );

        expect(
          factory.events,
          ['terminate', 'gone', 'release:wv0', 'dispose:0'],
        );
      });

      testInFakeTime('a page that blocks itself after the load is terminated '
          '(#360)', () async {
        factory.checkProbeHangs = true;

        await expectLater(
          manager.runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(
            isA<SourceScriptException>().having(
              (e) => e.loadFailed,
              'loadFailed',
              isFalse,
            ),
          ),
        );

        expect(
          factory.events,
          ['terminate', 'gone', 'release:wv0', 'dispose:0'],
        );
      });

      testInFakeTime('a renderer that dies before the script starts fails the '
          'run at once (#360)', () async {
        factory.checkProbeHangs = true;
        final stopwatch = clock.stopwatch()..start();
        final run = manager
            .runOnPage(
              url: 'https://x/p',
              code: 'const source = {};',
              function: 'search',
              baseUrl: 'https://x',
            )
            .then<Object?>((_) => null, onError: (Object e) => e);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final callbacks = factory.renderProcess.single;
        callbacks.gone!(
          callbacks.controller,
          RenderProcessGoneDetail(didCrash: false),
        );

        expect(
          await run,
          isA<SourceScriptException>().having(
            (e) => e.loadFailed,
            'loadFailed',
            isTrue,
          ),
        );
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
        expect(factory.callIds, isEmpty);
      });

      testInFakeTime('a slow page load never terminates the renderer (heavy pages)',
          () async {
        factory.loadHangs = true;

        await expectLater(
          manager.runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(
            isA<SourceScriptException>().having(
              (e) => e.message,
              'message',
              'search timed out loading the page after 0.05s',
            ),
          ),
        );

        expect(factory.events, ['release:wv0', 'dispose:0']);
      });

      testInFakeTime('a termination fails every in-flight page load at once, and the '
          'failed load does not terminate the new renderer again', () async {
        factory.loadHangsAt.add(0);
        final stopwatch = clock.stopwatch()..start();
        final pageRun = manager
            .runOnPage(
              url: 'https://x/p',
              code: 'const source = {};',
              function: 'search',
              baseUrl: 'https://x',
              timeout: const Duration(seconds: 30),
            )
            .then<Object?>((_) => null, onError: (Object e) => e);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Another call (index 1) runs away and is terminated.
        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));
        final error = await pageRun.timeout(const Duration(seconds: 2));

        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
        expect(error, isA<SourceScriptException>());
        expect(
          (error as SourceScriptException).message,
          contains('renderer'),
        );
        expect(error.timedOut, isTrue);
        expect(error.function, 'search');
        expect(error.url, 'https://x/p');
        expect(factory.events.where((e) => e == 'terminate'), hasLength(1));
        // Both webviews were disposed.
        expect(
          factory.events,
          containsAll(['dispose:0', 'dispose:1']),
        );
      });

      testInFakeTime('a blank page that never loads terminates the renderer too',
          () async {
        factory.loadHangs = true;

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

        expect(
          factory.events,
          ['terminate', 'gone', 'release:wv0', 'dispose:0'],
        );
      });

      testInFakeTime('a script that merely threw leaves the renderer alone', () async {
        factory.reply =
            () => (handler: 'sourceError', payload: {'message': 'boom'});

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

        expect(factory.events, isNot(contains('terminate')));
      });

      testInFakeTime('a failing termination never masks the timeout', () async {
        terminateFails = true;

        await expectLater(
          blankRun(),
          throwsA(
            isA<SourceScriptException>().having(
              (e) => e.message,
              'message',
              'searchUrl timed out after 0.1s',
            ),
          ),
        );
        expect(factory.events, ['terminate', 'release:wv0', 'dispose:0']);
      });

      testInFakeTime('iOS never asks to terminate', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

        expect(factory.events, ['dispose:0']);
      });

      // Issue #241: a webview disposed before Chromium reports the renderer
      // gone gets a plain WebViewClient that does not handle the event, and
      // Android then kills the whole app.
      testInFakeTime('the timed-out webview is disposed only after the gone event',
          () async {
        await expectLater(
          manager.runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(isA<SourceScriptException>()),
        );

        expect(
          factory.events,
          containsAllInOrder(['terminate', 'gone', 'dispose:0']),
        );
      });

      testInFakeTime('without a gone event the terminate falls back after '
          'disposeTimeout and still fails pending calls', () async {
        goneOnTerminate = false;
        factory.loadHangsAt.add(0);
        final pageRun = manager
            .runOnPage(
              url: 'https://x/p',
              code: 'const source = {};',
              function: 'search',
              baseUrl: 'https://x',
              timeout: const Duration(seconds: 30),
            )
            .then<Object?>((_) => null, onError: (Object e) => e);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final stopwatch = clock.stopwatch()..start();

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));
        final error = await pageRun.timeout(const Duration(seconds: 2));

        expect(
          stopwatch.elapsed,
          greaterThanOrEqualTo(HeadlessWebviewManager.disposeTimeout),
        );
        expect(
          stopwatch.elapsed,
          lessThan(
            HeadlessWebviewManager.disposeTimeout + const Duration(seconds: 3),
          ),
        );
        expect(error, isA<SourceScriptException>());
        expect(factory.events, contains('dispose:1'));
      });

      testInFakeTime('overlapping terminations share one gone report: no call waits '
          'out disposeTimeout', () async {
        onlyFirstTerminateKills = true;
        Future<Object?> pageRun() => manager
            .runOnPage(
              url: 'https://x/p',
              code: 'const source = {};',
              function: 'search',
              baseUrl: 'https://x',
              timeout: const Duration(milliseconds: 50),
            )
            .then<Object?>((_) => null, onError: (Object e) => e);
        final stopwatch = clock.stopwatch()..start();

        final errors = await Future.wait([pageRun(), pageRun()]);

        expect(errors, everyElement(isA<SourceScriptException>()));
        expect(factory.events.where((e) => e == 'terminate'), hasLength(2));
        expect(stopwatch.elapsed, lessThan(HeadlessWebviewManager.disposeTimeout));
      });

      testInFakeTime('a webview disposed while a termination waits for its gone report '
          'is disposed only after it', () async {
        goneDelay = const Duration(milliseconds: 300);
        // Call 0 waits for a page that never loads; its load times out
        // (no termination) inside the gone window of call 1's termination.
        factory.loadHangsAt.add(0);
        final pageRun = manager
            .runOnPage(
              url: 'https://x/p',
              code: 'const source = {};',
              function: 'search',
              baseUrl: 'https://x',
              timeout: const Duration(milliseconds: 200),
            )
            .then<Object?>((_) => null, onError: (Object e) => e);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));
        await pageRun;

        expect(
          factory.events,
          containsAllInOrder(['terminate', 'release:wv0', 'gone', 'dispose:0']),
        );
      });

      // A page run that gets no answer; resolves to its error.
      Future<Object?> failingPageRun(Duration timeout) => manager
          .runOnPage(
            url: 'https://x/p',
            code: 'const source = {};',
            function: 'search',
            baseUrl: 'https://x',
            timeout: timeout,
          )
          .then<Object?>((_) => null, onError: (Object e) => e);

      Future<void> untilEvent(String event) async {
        while (!factory.events.contains(event)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      testInFakeTime('a termination that starts during release still delays dispose',
          () async {
        goneDelay = const Duration(milliseconds: 300);
        final gate = releaseGate = Completer<void>();
        factory.loadHangsAt.add(0);
        final pageRun = failingPageRun(const Duration(milliseconds: 50));
        await untilEvent('release:wv0');

        final other = expectLater(
          blankRun(),
          throwsA(isA<SourceScriptException>()),
        );
        await untilEvent('terminate');
        gate.complete();
        await Future.wait([pageRun, other]);

        expect(
          factory.events,
          containsAllInOrder(['release:wv0', 'terminate', 'gone', 'dispose:0']),
        );
      });

      testInFakeTime('a termination that kills nothing frees the waiting dispose',
          () async {
        terminateKillsNothing = true;
        terminateDelay = const Duration(milliseconds: 300);
        factory.loadHangsAt.add(0);
        final stopwatch = clock.stopwatch()..start();
        final pageRun = failingPageRun(const Duration(milliseconds: 200));

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));
        await pageRun;

        expect(factory.events, containsAllInOrder(['terminate', 'dispose:0']));
        expect(
          stopwatch.elapsed,
          lessThan(HeadlessWebviewManager.disposeTimeout),
        );
      });

      testInFakeTime('a termination that outlives its gone report frees the dispose of '
          'a later one', () async {
        // Termination 1 is reported gone before its call returns; meanwhile
        // termination 2 starts, finds no renderer and gets no report.
        onlyFirstTerminateKills = true;
        terminateDelay = const Duration(milliseconds: 400);
        final stopwatch = clock.stopwatch()..start();
        final first = expectLater(
          blankRun(),
          throwsA(isA<SourceScriptException>()),
        );
        await untilEvent('gone');

        // Its page loads; the script never answers, so it terminates.
        await failingPageRun(const Duration(milliseconds: 50));
        await first;

        expect(terminates, 2);
        expect(factory.events, contains('dispose:1'));
        expect(
          stopwatch.elapsed,
          lessThan(HeadlessWebviewManager.disposeTimeout),
        );
      });

      testInFakeTime('dispose() goes through the bounded path', () async {
        factory.loadHangs = true;
        factory.disposeHangs = true;
        final runs = [
          failingPageRun(const Duration(seconds: 30)),
          failingPageRun(const Duration(seconds: 30)),
        ];
        await Future<void>.delayed(const Duration(milliseconds: 20));

        await manager.dispose().timeout(
          HeadlessWebviewManager.disposeTimeout + const Duration(seconds: 1),
        );

        expect(factory.events, containsAll(['release:wv0', 'release:wv1']));
        expect(factory.events, containsAll(['dispose:0', 'dispose:1']));
        expect(manager.trackedWebviewCount, 0);

        // End the runs, so nothing leaks into the next test.
        final callbacks = factory.renderProcess.first;
        callbacks.gone!(
          callbacks.controller,
          RenderProcessGoneDetail(didCrash: false),
        );
        await Future.wait(runs);
      });

      testInFakeTime('a failing release call never blocks dispose', () async {
        releaseFails = true;

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

        expect(
          factory.events,
          ['terminate', 'gone', 'release:wv0', 'dispose:0'],
        );
      });

      testInFakeTime('release is not sent off Android', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        await expectLater(blankRun(), throwsA(isA<SourceScriptException>()));

        expect(factory.events.where((e) => e.startsWith('release:')), isEmpty);
      });
    });

    testInFakeTime('a renderer that keeps dying fails the call, no endless retry', () async {
      factory.goneOnRun = true;
      factory.goneOnRunCount = 10;

      await expectLater(
        blankRun(),
        throwsA(
          isA<SourceScriptException>()
              .having((e) => e.function, 'function', 'searchUrl')
              .having((e) => e.message, 'message', contains('renderer')),
        ),
      );
      expect(factory.calls, 2);
    });
  });

  group('robustness', () {
    setUp(() {
      factory.reply =
          () => (handler: 'sourceResult', payload: {'value': '{"items":[]}'});
    });

    Future<ScriptRunResult> runPage() => manager.runOnPage(
      url: 'https://x/p',
      code: 'const source = {};',
      function: 'search',
      baseUrl: 'https://x',
    );

    testInFakeTime('a failing cache read is a miss', () async {
      when(() => cache.getFileFromCache(any())).thenThrow(Exception('io'));
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));

      final result = await runPage();
      expect(result.value, {'items': []});
      expect(result.fromCache, isFalse);
    });

    testInFakeTime('a corrupt cached value is a miss', () async {
      final file = await MemoryCacheSystem().createFile('bad.json');
      await file.writeAsString('{not json');
      when(() => cache.getFileFromCache(any())).thenAnswer(
        (_) async => FileInfo(
          file,
          FileSource.Cache,
          DateTime.now().add(const Duration(minutes: 30)),
          'k',
        ),
      );
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));

      final result = await runPage();
      expect(result.value, {'items': []});
      expect(result.fromCache, isFalse);
      expect(factory.calls, 1);
    });

    testInFakeTime('a failing cache write does not fail the run', () async {
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenThrow(Exception('disk full'));

      final result = await runPage();
      expect(result.value, {'items': []});
    });

    testInFakeTime('non-JSON args fail as a SourceScriptException future', () async {
      await expectLater(
        manager.runOnBlank(
          code: 'const source = {};',
          function: 'searchUrl',
          baseUrl: 'https://x',
          args: [Object()],
        ),
        throwsA(
          isA<SourceScriptException>().having(
            (e) => e.function,
            'function',
            'searchUrl',
          ),
        ),
      );
      expect(factory.calls, 0);
    });

    testInFakeTime('a hung dispose cannot wedge the warm blank mutex', () async {
      factory.reply = null;
      factory.disposeHangs = true;
      Future<Object?> run() => manager.runOnBlank(
        code: 'const source = {};',
        function: 'searchUrl',
        baseUrl: 'https://x',
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(run(), throwsA(isA<SourceScriptException>()));
      await expectLater(run(), throwsA(isA<SourceScriptException>()));
      expect(factory.calls, 2);
    });

    testInFakeTime('a hung dispose cannot wedge a page run', () async {
      factory.disposeHangs = true;
      when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
      when(
        () => cache.putFile(
          any(),
          any(),
          fileExtension: any(named: 'fileExtension'),
          maxAge: any(named: 'maxAge'),
        ),
      ).thenAnswer((_) async => MemoryCacheSystem().createFile('put.json'));

      expect((await runPage()).value, {'items': []});
    });

    testInFakeTime('a failed source ctx load is retried on the next call', () async {
      var loads = 0;
      final retrying = HeadlessWebviewManager(
        log: log,
        htmlCacheManager: cache,
        webviewFactory: factory.call,
        loadSourceCtx: () async {
          loads++;
          if (loads == 1) throw Exception('asset missing');
          return '/*ctx*/';
        },
      );
      Future<Object?> run() => retrying.runOnBlank(
        code: 'const source = {};',
        function: 'searchUrl',
        baseUrl: 'https://x',
      );

      await expectLater(run(), throwsA(isA<Exception>()));
      expect(await run(), {'items': []});
      expect(loads, 2);
    });
  });

  test('HeadlessWebviewManager is a RunSourceScriptUseCase', () {
    expect(manager, isA<RunSourceScriptUseCase>());
  });
}
