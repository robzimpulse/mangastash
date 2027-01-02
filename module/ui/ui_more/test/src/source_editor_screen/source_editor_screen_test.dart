/// Widget tests for SourceEditorScreen (issue #115, spec §10/§10.1): the
/// editor field's smart-punctuation settings, Test (script errors with their
/// line, validation failures, header parse errors), Copy fix prompt (runs a
/// capturing Test first when there is no page HTML yet), Open Debug Browser
/// after a Cloudflare page (issue #310), Paste answer, Save
/// (rejections as a banner, failing-test confirmation), Reset to built-in and
/// the missing-source error state.
///
/// Run: `cd module/ui/ui_more && fvm flutter test test/src/source_editor_screen`.
/// Interactions are followed by [pumpFrames] instead of pumpAndSettle, which
/// times out while something on the screen loads (see CLAUDE.md).
import 'dart:async';

import 'package:core_network/core_network.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_more/src/source_editor_screen/source_editor_screen.dart';
import 'package:ui_more/src/source_editor_screen/source_editor_screen_cubit.dart';

class _MockSourceRegistry extends Mock implements SourceRegistry {}

class _MockRunner extends Mock implements RunSourceScriptUseCase {}

class _MockRecrawl extends Mock implements RecrawlUseCase {}

class _FakeContext extends Fake implements BuildContext {}

/// Counts editor-to-cubit pushes and throws past [limit]: a feedback loop
/// between the text controller and the cubit (the iOS freeze) then fails the
/// test with an error instead of spinning the microtask queue forever.
class _CountingCubit extends SourceEditorScreenCubit {
  _CountingCubit({
    required super.id,
    super.function,
    super.url,
    required super.registry,
    required super.runner,
    required super.promptBuilder,
    required super.recrawlUseCase,
  });

  static const int limit = 500;

  int updateCalls = 0;

  @override
  void updateCode(String code) {
    if (++updateCalls > limit) {
      throw StateError(
        'updateCode called more than $limit times: feedback loop',
      );
    }
    super.updateCode(code);
  }
}

String _code({
  String id = 'asura-scans',
  String name = 'Asura Scans',
  String body = 'const source = {};',
}) {
  return '// ==MangaStashSource==\n'
      '// {"id": "$id", "name": "$name", '
      '"baseUrl": "https://asurascans.com", "version": 1, "contract": 1, '
      '"hosts": ["asurascans.com"]}\n'
      '// ==/MangaStashSource==\n'
      '$body\n';
}

SourceEntry _entry(SourceStatus status, {String? code, String? shippedCode}) {
  return SourceEntry(
    script: SourceScript.parse(code ?? _code()),
    status: status,
    shipped: SourceScript.parse(shippedCode ?? _code()),
  );
}

/// A value that neither encodes as JSON nor prints.
class _Unprintable {
  @override
  String toString() => throw StateError('no text');
}

/// A search result with one valid card.
const Map<String, Object> _oneCard = {
  'items': [
    {'title': 'Solo', 'webUrl': 'https://asurascans.com/comics/solo'},
  ],
};

void main() {
  late _MockSourceRegistry registry;
  late _MockRunner runner;
  late _MockRecrawl recrawl;
  late BehaviorSubject<List<SourceEntry>> entries;
  late List<String> calls;
  late String? clipboardText;
  late String? copiedText;
  SourceEditorScreenCubit? cubit;

  setUpAll(() => registerFallbackValue(_FakeContext()));

  setUp(() {
    registry = _MockSourceRegistry();
    runner = _MockRunner();
    recrawl = _MockRecrawl();
    entries = BehaviorSubject.seeded([_entry(SourceStatus.modified)]);
    calls = [];
    clipboardText = null;
    copiedText = null;
    when(() => registry.entries).thenAnswer((_) => entries.stream);
    when(() => runner.evict(url: any(named: 'url'))).thenAnswer((_) async {});
    when(
      () => runner.runOnBlank(
        code: any(named: 'code'),
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        args: any(named: 'args'),
        timeout: any(named: 'timeout'),
      ),
    ).thenAnswer((_) async {
      calls.add('runOnBlank');
      return 'https://asurascans.com/browse';
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            final text = clipboardText;
            return text == null ? null : <String, dynamic>{'text': text};
          }
          if (call.method == 'Clipboard.setData') {
            calls.add('setData');
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await cubit?.close();
    cubit = null;
    await entries.close();
  });

  /// Stubs runOnPage to return [value] with [html], or to throw [error];
  /// when [gate] is given the run waits for it to complete.
  void stubPage({
    Object? value,
    String? html,
    Object? error,
    Completer<void>? gate,
  }) {
    when(
      () => runner.runOnPage(
        url: any(named: 'url'),
        code: any(named: 'code'),
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: any(named: 'useCache'),
        captureHtml: any(named: 'captureHtml'),
      ),
    ).thenAnswer((_) async {
      calls.add('runOnPage');
      await gate?.future;
      if (error != null) throw error;
      return ScriptRunResult(
        value: value,
        html: html,
        elapsed: const Duration(milliseconds: 1200),
      );
    });
  }

  Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    String id = 'asura-scans',
    String? function,
    String? url,
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final created = _CountingCubit(
      id: id,
      function: function,
      url: url,
      registry: registry,
      runner: runner,
      promptBuilder: FixPromptBuilder(
        loadAsset:
            (_) async =>
                'FN={{function}} ERR={{error}} STACK={{stack}} URL={{url}}',
        userAgent: () => 'UA',
      ),
      recrawlUseCase: recrawl,
    );
    cubit = created;
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<SourceEditorScreenCubit>.value(
          value: created,
          child: const SourceEditorScreen(),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  TextField editorField(WidgetTester tester) {
    return tester.widget<TextField>(find.byKey(SourceEditorScreen.editorKey));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await pumpFrames(tester);
  }

  testWidgets('editor field disables smart punctuation and suggestions', (
    tester,
  ) async {
    await pumpScreen(tester);

    final field = editorField(tester);
    expect(field.smartQuotesType, SmartQuotesType.disabled);
    expect(field.smartDashesType, SmartDashesType.disabled);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.maxLines, isNull);
    expect(field.keyboardType, TextInputType.multiline);
    expect(field.controller!.text, _code());
  });

  testWidgets('shows the locked name read-only', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Asura Scans'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('paste answer replaces the text with the js block', (
    tester,
  ) async {
    final pasted = _code(body: 'const source = { fixed: true };');
    clipboardText = 'Sure, here it is:\n```js\n$pasted```\nGood luck!';
    await pumpScreen(tester);

    await tapText(tester, 'Paste answer');

    final controller = editorField(tester).controller!;
    expect(controller.text, pasted.trim());
    expect(controller.selection, const TextSelection.collapsed(offset: 0));
    expect(find.text('Run Test before saving'), findsOneWidget);
  });

  testWidgets('rapid typing is not overwritten by older emitted code', (
    tester,
  ) async {
    await pumpScreen(tester);
    final controller = editorField(tester).controller!;
    final base = controller.text;

    // Several edits in a row without letting the cubit's stream deliver the
    // earlier emissions (what a fast IME burst does): the listener sees stale
    // states and must not write them back (that ping-pong froze the UI).
    for (final tail in ['a', 'ab', 'abc', 'abcd']) {
      controller.value = TextEditingValue(
        text: '$base$tail',
        selection: TextSelection.collapsed(offset: base.length + tail.length),
      );
    }
    await pumpFrames(tester);

    expect(controller.text, '${base}abcd');
    expect(cubit!.state.code, '${base}abcd');
    expect((cubit! as _CountingCubit).updateCalls, lessThan(20));
    expect(
      controller.selection,
      TextSelection.collapsed(offset: base.length + 4),
    );
  });

  testWidgets('entering text several times in a row keeps the last text', (
    tester,
  ) async {
    await pumpScreen(tester);
    final controller = editorField(tester).controller!;
    final base = controller.text;
    final field = find.byKey(SourceEditorScreen.editorKey);

    await tester.enterText(field, '${base}x');
    await tester.enterText(field, '${base}xy');
    await tester.enterText(field, '${base}xyz');
    await pumpFrames(tester);

    expect(controller.text, '${base}xyz');
    expect(cubit!.state.code, '${base}xyz');
  });

  testWidgets('paste after typing still replaces the text', (tester) async {
    final pasted = _code(body: 'const source = { fixed: true };');
    clipboardText = '```js\n$pasted```';
    await pumpScreen(tester);
    final controller = editorField(tester).controller!;
    controller.text = '${controller.text}typed';
    await pumpFrames(tester);

    await tapText(tester, 'Paste answer');

    expect(controller.text, pasted.trim());
    expect(controller.selection.isValid, isTrue);
    expect(
      controller.selection.baseOffset,
      inInclusiveRange(0, controller.text.length),
    );
  });

  testWidgets('paste answer with a bare unfenced script inserts it raw', (
    tester,
  ) async {
    // A chatbot sometimes replies without any fence; the raw fallback lets
    // the script land (and SourceScript.parse report precisely on Test/Save)
    // like the list flow (review on #194).
    final pasted = _code(body: 'const source = { fixed: true };');
    clipboardText = pasted;
    await pumpScreen(tester);

    await tapText(tester, 'Paste answer');

    expect(editorField(tester).controller!.text, pasted.trim());
    expect(find.text('Run Test before saving'), findsOneWidget);
  });

  testWidgets('paste answer with unrelated prose keeps it for cleanup', (
    tester,
  ) async {
    // No fence and no header marker: there is nothing to extract, but the
    // raw text still lands so the user sees WHY nothing was recognized
    // (review on #194) — same fallback as the list flow.
    clipboardText = 'I could not fix it, sorry.';
    await pumpScreen(tester);

    await tapText(tester, 'Paste answer');

    expect(editorField(tester).controller!.text, 'I could not fix it, sorry.');
    expect(find.text('Run Test before saving'), findsOneWidget);
  });

  testWidgets('paste answer with an empty clipboard shows a snackbar', (
    tester,
  ) async {
    clipboardText = null;
    await pumpScreen(tester);

    await tapText(tester, 'Paste answer');

    expect(find.text('No script found in the clipboard'), findsOneWidget);
    expect(editorField(tester).controller!.text, _code());
  });

  testWidgets('test shows the script error with its line', (tester) async {
    stubPage(
      error: const SourceScriptException(
        function: 'manga',
        message: 'x is null',
        line: 12,
      ),
    );
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await tapText(tester, 'Test');

    expect(find.textContaining('line 12'), findsOneWidget);
    expect(find.textContaining('x is null'), findsOneWidget);
    verify(
      () => runner.runOnPage(
        url: 'https://asurascans.com/comics/a',
        code: _code(),
        function: 'manga',
        baseUrl: 'https://asurascans.com',
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: false,
        captureHtml: true,
      ),
    ).called(1);
  });

  testWidgets('test shows the JSON, elapsed time and validation failure', (
    tester,
  ) async {
    stubPage(value: {'title': ''});
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await tapText(tester, 'Test');

    expect(find.textContaining('"title": ""'), findsOneWidget);
    expect(find.textContaining('missing title'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+ ms')), findsOneWidget);
  });

  testWidgets('a page load failure shows as an error, not validation', (
    tester,
  ) async {
    stubPage(error: FailedParsingHtmlException('https://asurascans.com/x'));
    await pumpScreen(
      tester,
      function: 'images',
      url: 'https://asurascans.com/x',
    );

    await tapText(tester, 'Test');

    expect(find.text('Error'), findsOneWidget);
    expect(find.textContaining('Validation failed'), findsNothing);
  });

  testWidgets('test of search computes the search URL first', (tester) async {
    stubPage(
      value: {
        'items': [
          {'title': 'Solo', 'webUrl': 'https://asurascans.com/comics/solo'},
        ],
      },
    );
    await pumpScreen(tester);

    await tester.enterText(find.byKey(SourceEditorScreen.inputKey), 'solo');
    await tapText(tester, 'Test');

    expect(calls, ['runOnBlank', 'runOnPage']);
    verify(
      () => runner.runOnPage(
        url: 'https://asurascans.com/browse',
        code: any(named: 'code'),
        function: 'search',
        baseUrl: any(named: 'baseUrl'),
        searchTerm: 'solo',
        timeout: any(named: 'timeout'),
        useCache: false,
        captureHtml: true,
      ),
    ).called(1);
    expect(find.textContaining('Valid'), findsOneWidget);
  });

  testWidgets('test with a broken header shows the parse error inline', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.enterText(
      find.byKey(SourceEditorScreen.editorKey),
      'const source = {};',
    );
    await pumpFrames(tester);
    await tapText(tester, 'Test');

    expect(
      find.text('Script must start with "// ==MangaStashSource==" header'),
      findsOneWidget,
    );
    verifyNever(
      () => runner.runOnPage(
        url: any(named: 'url'),
        code: any(named: 'code'),
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: any(named: 'useCache'),
        captureHtml: any(named: 'captureHtml'),
      ),
    );
  });

  testWidgets('copy fix prompt without a run tests first, then copies', (
    tester,
  ) async {
    stubPage(value: _oneCard, html: '<html>page</html>');
    await pumpScreen(tester);

    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['runOnBlank', 'runOnPage', 'setData']);
    verify(
      () => runner.runOnPage(
        url: any(named: 'url'),
        code: any(named: 'code'),
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: false,
        captureHtml: true,
      ),
    ).called(1);
    expect(
      copiedText,
      'FN=search ERR=no error — improve or verify '
      'STACK= URL=https://asurascans.com/browse',
    );
    expect(find.text('Prompt copied — paste it into any chatbot'), findsOne);
  });

  testWidgets('a search with 0 items fails and feeds the prompt', (
    tester,
  ) async {
    stubPage(value: {'items': <Object>[]}, html: '<html>empty</html>');
    await pumpScreen(tester);

    await tapText(tester, 'Test');
    expect(
      find.text('Validation failed: search returned 0 items'),
      findsOneWidget,
    );

    await tapText(tester, 'Copy fix prompt');
    expect(
      copiedText,
      'FN=search ERR=search returned 0 items '
      'STACK= URL=https://asurascans.com/browse',
    );
  });

  testWidgets('a genre list without ids fails (#375)', (tester) async {
    stubPage(
      value: [
        {'name': 'Action'},
      ],
    );
    await pumpScreen(
      tester,
      function: 'tags',
      url: 'https://asurascans.com/browse',
    );

    await tapText(tester, 'Test');

    expect(find.text('Validation failed: missing id, name'), findsOneWidget);
  });

  testWidgets('copy fix prompt re-runs Test after the code changed', (
    tester,
  ) async {
    stubPage(value: _oneCard, html: '<html>page</html>');
    await pumpScreen(tester);
    await tapText(tester, 'Test');

    final edited = _code(body: 'const source = { v: 2 };');
    await tester.enterText(find.byKey(SourceEditorScreen.editorKey), edited);
    await pumpFrames(tester);
    calls.clear();
    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['runOnBlank', 'runOnPage', 'setData']);
    verify(
      () => runner.runOnPage(
        url: any(named: 'url'),
        code: edited,
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: false,
        captureHtml: true,
      ),
    ).called(1);
  });

  testWidgets('copy fix prompt re-runs Test after the input changed', (
    tester,
  ) async {
    stubPage(value: _oneCard, html: '<html>page</html>');
    await pumpScreen(tester);
    await tapText(tester, 'Test');

    await tester.enterText(find.byKey(SourceEditorScreen.inputKey), 'solo');
    await pumpFrames(tester);
    calls.clear();
    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['runOnBlank', 'runOnPage', 'setData']);
  });

  testWidgets('copy fix prompt re-runs Test after the function changed', (
    tester,
  ) async {
    stubPage(value: {'title': 'Solo'}, html: '<html>page</html>');
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tapText(tester, 'Test');

    await tester.tap(find.byType(DropdownButton<String>));
    await pumpFrames(tester);
    await tapText(tester, 'chapters');
    calls.clear();
    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['runOnPage', 'setData']);
    expect(copiedText, startsWith('FN=chapters '));
  });

  testWidgets('a failing URL builder is named and no page URL is sent', (
    tester,
  ) async {
    when(
      () => runner.runOnBlank(
        code: any(named: 'code'),
        function: any(named: 'function'),
        baseUrl: any(named: 'baseUrl'),
        args: any(named: 'args'),
        timeout: any(named: 'timeout'),
      ),
    ).thenAnswer(
      (_) async =>
          throw const SourceScriptException(
            function: 'searchUrl',
            message: 'params is undefined',
            line: 3,
          ),
    );
    await pumpScreen(tester);
    await tester.enterText(find.byKey(SourceEditorScreen.inputKey), 'solo');
    await pumpFrames(tester);

    await tapText(tester, 'Copy fix prompt');

    expect(find.text('Error in searchUrl at line 3'), findsOneWidget);
    expect(
      copiedText,
      'FN=searchUrl ERR=line 3: params is undefined '
      'STACK= URL=(no page loaded)',
    );
  });

  testWidgets('test runs never evict the production cache', (tester) async {
    // A list where an object is expected makes the adapter evict the URL.
    stubPage(value: <Object>[1, 2]);
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await tapText(tester, 'Test');

    expect(find.textContaining('Invalid result'), findsOneWidget);
    verifyNever(() => runner.evict(url: any(named: 'url')));
  });

  testWidgets('copy fix prompt reuses the last run and its error', (
    tester,
  ) async {
    stubPage(
      error: const SourceScriptException(
        function: 'manga',
        message: 'x is null',
        line: 12,
        html: '<html>broken</html>',
      ),
    );
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tapText(tester, 'Test');
    calls.clear();

    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['setData']);
    expect(
      copiedText,
      'FN=manga ERR=line 12: x is null STACK= '
      'URL=https://asurascans.com/comics/a',
    );
  });

  testWidgets('copy fix prompt includes the stack of the script error', (
    tester,
  ) async {
    stubPage(
      error: const SourceScriptException(
        function: 'manga',
        message: 'x is null',
        line: 12,
        stack: 'manga@source.js:12:5\nglobal code@about:blank',
        html: '<html>broken</html>',
      ),
    );
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tapText(tester, 'Test');

    await tapText(tester, 'Copy fix prompt');

    // The stack names the failing frame inside the script, so the fixer does
    // not have to rediscover it (review on #194).
    expect(
      copiedText,
      contains('STACK=manga@source.js:12:5\nglobal code@about:blank'),
    );
  });

  testWidgets('save with a rejected name shows a banner and keeps the text', (
    tester,
  ) async {
    when(() => registry.save(any())).thenAnswer(
      (_) async =>
          throw const SourceScriptRejected(
            'Name is locked: expected "Asura Scans"',
          ),
    );
    final renamed = _code(name: 'Asura Scans 2');
    await pumpScreen(tester);

    await tester.enterText(find.byKey(SourceEditorScreen.editorKey), renamed);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Save'));
    await pumpFrames(tester);

    verify(() => registry.save(renamed)).called(1);
    expect(find.textContaining('Name is locked'), findsOneWidget);
    expect(editorField(tester).controller!.text, renamed);
  });

  testWidgets('save rejects a changed id and keeps the text', (tester) async {
    final forked = _code(id: 'asura-scans-fixed');
    await pumpScreen(tester);

    await tester.enterText(find.byKey(SourceEditorScreen.editorKey), forked);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Save'));
    await pumpFrames(tester);

    expect(find.text('Id is locked: expected "asura-scans"'), findsOneWidget);
    verifyNever(() => registry.save(any()));
    expect(editorField(tester).controller!.text, forked);
  });

  testWidgets('a stale failing run does not ask before saving', (tester) async {
    stubPage(
      error: const SourceScriptException(function: 'manga', message: 'boom'),
    );
    final edited = _code(body: 'const source = { v: 2 };');
    when(
      () => registry.save(any()),
    ).thenAnswer((_) async => _entry(SourceStatus.modified, code: edited));
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tapText(tester, 'Test');

    await tester.enterText(find.byKey(SourceEditorScreen.editorKey), edited);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Save'));
    await pumpFrames(tester);

    expect(find.text('Test is failing. Save anyway?'), findsNothing);
    verify(() => registry.save(edited)).called(1);
  });

  testWidgets('save is disabled while a test runs', (tester) async {
    final gate = Completer<void>();
    stubPage(value: {'title': 'Solo'}, gate: gate);
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tester.enterText(
      find.byKey(SourceEditorScreen.editorKey),
      _code(body: 'const source = { v: 2 };'),
    );
    await pumpFrames(tester);

    await tapText(tester, 'Test');
    IconButton save() => tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.save),
        matching: find.byType(IconButton),
      ),
    );
    expect(save().onPressed, isNull);

    gate.complete();
    await pumpFrames(tester);
    expect(save().onPressed, isNotNull);
  });

  testWidgets('saving after a failing test asks for confirmation', (
    tester,
  ) async {
    stubPage(
      error: const SourceScriptException(function: 'manga', message: 'boom'),
    );
    final edited = _code(body: 'const source = { v: 2 };');
    when(
      () => registry.save(any()),
    ).thenAnswer((_) async => _entry(SourceStatus.modified, code: edited));
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tester.enterText(find.byKey(SourceEditorScreen.editorKey), edited);
    await pumpFrames(tester);
    await tapText(tester, 'Test');

    await tester.tap(find.byTooltip('Save'));
    await pumpFrames(tester);

    expect(find.text('Test is failing. Save anyway?'), findsOneWidget);
    verifyNever(() => registry.save(any()));

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Save'),
      ),
    );
    await pumpFrames(tester);

    verify(() => registry.save(edited)).called(1);
    expect(cubit!.state.savedCode, edited);
  });

  testWidgets('reset confirms, then restores the built-in script', (
    tester,
  ) async {
    final shippedCode = _code(body: 'const source = { shipped: true };');
    when(() => registry.reset('asura-scans')).thenAnswer((_) async {
      entries.add([
        _entry(
          SourceStatus.shipped,
          code: shippedCode,
          shippedCode: shippedCode,
        ),
      ]);
    });
    await pumpScreen(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpFrames(tester);
    await tapText(tester, 'Reset to built-in');
    verifyNever(() => registry.reset(any()));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Reset'),
      ),
    );
    await pumpFrames(tester);

    verify(() => registry.reset('asura-scans')).called(1);
    expect(editorField(tester).controller!.text, shippedCode);
  });

  testWidgets('update available offers to view the new version', (
    tester,
  ) async {
    final shippedCode = _code(body: 'const source = { newer: true };');
    entries.add([
      _entry(SourceStatus.updateAvailable, shippedCode: shippedCode),
    ]);
    await pumpScreen(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpFrames(tester);
    await tapText(tester, 'View new version');

    expect(find.textContaining('newer: true'), findsOneWidget);
  });

  testWidgets('a built-in source has no reset action', (tester) async {
    entries.add([_entry(SourceStatus.shipped)]);
    await pumpScreen(tester);

    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });

  testWidgets('an unknown id shows an error state', (tester) async {
    await pumpScreen(tester, id: 'gone');

    expect(find.text('Source not found'), findsOneWidget);
    expect(find.byKey(SourceEditorScreen.editorKey), findsNothing);
  });

  testWidgets('reports empty chapter as a clear validation notice (#247)', (
    tester,
  ) async {
    when(
      () => runner.runOnPage(
        url: any(named: 'url'),
        code: any(named: 'code'),
        function: 'images',
        baseUrl: any(named: 'baseUrl'),
        searchTerm: any(named: 'searchTerm'),
        timeout: any(named: 'timeout'),
        useCache: any(named: 'useCache'),
        captureHtml: any(named: 'captureHtml'),
      ),
    ).thenAnswer(
      (_) async => const ScriptRunResult(
        value: <Object?>[],
        elapsed: Duration(milliseconds: 5),
        html: '<div class="reading-content"></div>',
      ),
    );

    await pumpScreen(
      tester,
      function: 'images',
      url: 'https://manhuaplus.com/manga/x/ch-1/',
    );
    await cubit!.test();
    await pumpFrames(tester);

    expect(cubit!.state.lastRun?.validation, 'Chapter has no images yet');
    expect(cubit!.state.lastRun?.error, isNull);
  });

  testWidgets('a failed test run frees the button', (tester) async {
    stubPage(value: _Unprintable());
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await expectLater(cubit!.test(), completes);

    expect(cubit!.state.isRunning, isFalse);
    expect(cubit!.state.message, contains('no text'));
  });

  testWidgets('a value that is not JSON shows as text', (tester) async {
    stubPage(value: double.nan);
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await cubit!.test();

    expect(cubit!.state.lastRun?.json, 'NaN');
  });

  testWidgets('a clipboard error shows a message', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            throw PlatformException(code: 'denied');
          }
          return null;
        });
    await pumpScreen(tester);

    await tapText(tester, 'Paste answer');

    expect(find.text('Cannot read the clipboard'), findsOneWidget);
    expect(editorField(tester).controller!.text, _code());
  });

  testWidgets('copy fix prompt still copies after an edit during its test', (
    tester,
  ) async {
    final gate = Completer<void>();
    stubPage(value: {'title': 'Solo'}, html: '<html></html>', gate: gate);
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );

    await tapText(tester, 'Copy fix prompt');
    await tester.enterText(
      find.byKey(SourceEditorScreen.editorKey),
      _code(body: 'const source = { v: 2 };'),
    );
    gate.complete();
    await pumpFrames(tester);

    expect(calls, ['runOnPage', 'setData']);
    expect(copiedText, contains('FN=manga'));
  });

  testWidgets('copy fix prompt copies no older run when its test fails', (
    tester,
  ) async {
    stubPage(value: {'title': 'Solo'});
    await pumpScreen(
      tester,
      function: 'manga',
      url: 'https://asurascans.com/comics/a',
    );
    await tapText(tester, 'Test');
    stubPage(value: _Unprintable());
    calls.clear();

    await tapText(tester, 'Copy fix prompt');

    expect(calls, ['runOnPage']);
    expect(find.textContaining('no text'), findsOneWidget);
  });

  group('a Cloudflare page (#310)', () {
    const blocked = 'https://asurascans.com/browse';

    /// Makes the visible page stay open until [gate] completes.
    void stubVisit([Completer<void>? gate]) {
      when(
        () => recrawl.execute(
          context: any(named: 'context'),
          url: any(named: 'url'),
        ),
      ).thenAnswer((_) async => gate?.future);
    }

    int pageRuns() => calls.where((call) => call == 'runOnPage').length;

    testWidgets('offers Open Debug Browser with the blocked URL', (
      tester,
    ) async {
      stubVisit();
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);

      await tapText(tester, 'Test');
      expect(find.textContaining('Cloudflare challenge page'), findsOneWidget);
      await tapText(tester, 'Open Debug Browser');

      verify(
        () => recrawl.execute(context: any(named: 'context'), url: blocked),
      ).called(1);
    });

    testWidgets('runs Test once, with the current text, after the visit', (
      tester,
    ) async {
      final gate = Completer<void>();
      final edited = _code(body: 'const source = { edited: true };');
      stubVisit(gate);
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');

      await tapText(tester, 'Open Debug Browser');
      editorField(tester).controller!.text = edited;
      await pumpFrames(tester);
      expect(pageRuns(), 1);

      gate.complete();
      await pumpFrames(tester);

      expect(pageRuns(), 2);
      expect(cubit!.state.lastRun!.code, edited);
      // Still blocked: the user decides again, nothing loops.
      expect(find.text('Open Debug Browser'), findsOneWidget);
    });

    testWidgets('a passed check shows the result', (tester) async {
      final gate = Completer<void>();
      stubVisit(gate);
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');
      await tapText(tester, 'Open Debug Browser');

      stubPage(value: _oneCard);
      gate.complete();
      await pumpFrames(tester);

      expect(find.text('Valid — 1 item'), findsOneWidget);
      expect(find.text('Open Debug Browser'), findsNothing);
    });

    testWidgets('no Test runs when the screen closed during the visit', (
      tester,
    ) async {
      final gate = Completer<void>();
      stubVisit(gate);
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');
      await tapText(tester, 'Open Debug Browser');

      // The subject lives outside the test's fake clock, so must the close.
      await tester.runAsync(() => cubit!.close());
      gate.complete();
      await pumpFrames(tester);

      expect(pageRuns(), 1);
    });

    testWidgets('an error of the visit shows, and Test still runs', (
      tester,
    ) async {
      when(
        () => recrawl.execute(
          context: any(named: 'context'),
          url: any(named: 'url'),
        ),
      ).thenAnswer((_) async => throw StateError('cache is locked'));
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');

      await tapText(tester, 'Open Debug Browser');

      expect(find.textContaining('cache is locked'), findsOneWidget);
      expect(pageRuns(), 2);
    });

    testWidgets('the button is hidden while Test runs', (tester) async {
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');
      expect(find.text('Open Debug Browser'), findsOneWidget);

      final gate = Completer<void>();
      stubPage(error: CloudflareChallengeException(blocked), gate: gate);
      await tapText(tester, 'Test');
      expect(find.text('Open Debug Browser'), findsNothing);

      gate.complete();
      await pumpFrames(tester);
      expect(find.text('Open Debug Browser'), findsOneWidget);
    });

    testWidgets('the fix prompt names the Cloudflare error', (tester) async {
      stubPage(error: CloudflareChallengeException(blocked));
      await pumpScreen(tester);
      await tapText(tester, 'Test');

      await tapText(tester, 'Copy fix prompt');

      expect(copiedText, contains('Cloudflare challenge page at $blocked'));
    });

    for (final error in [
      const SourceScriptException(
        function: 'search',
        message: 'x is null',
        url: blocked,
      ),
      FailedParsingHtmlException(blocked),
    ]) {
      testWidgets('${error.runtimeType} does not offer the browser', (
        tester,
      ) async {
        stubPage(error: error);
        await pumpScreen(tester);

        await tapText(tester, 'Test');

        expect(cubit!.state.lastRun!.failed, isTrue);
        expect(find.text('Open Debug Browser'), findsNothing);
      });
    }
  });
}
