/// Widget tests for AddSourceScreen: prompt generation (with and without URL,
/// plus asset-load failure), clipboard paste (fenced, raw, empty), inline
/// parse/rejection errors cleared on edit/paste, direct OS paste of a fenced
/// chatbot reply, trust confirmation (add/enable vs replace vs cancel), and
/// double-tap re-entry guard.
///
/// Run: `cd module/ui/ui_more && fvm flutter test test/src/add_source_screen`.
/// ScaffoldScreen shimmers forever, so interactions use [pumpFrames] instead
/// of pumpAndSettle (see CLAUDE.md).
import 'dart:async';

import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_more/src/add_source_screen/add_source_screen.dart';
import 'package:ui_more/src/add_source_screen/add_source_screen_cubit.dart';

class _MockSourceRegistry extends Mock implements SourceRegistry {}

class _MockListenSourcesUseCase extends Mock implements ListenSourcesUseCase {}

class _MockUpdateSourcesUseCase extends Mock implements UpdateSourcesUseCase {}

class _MockSource extends Mock implements SourceExternal {}

String _code(String id, String name, {List<String>? hosts, int version = 1}) {
  final hostList = (hosts ?? ['$id.com']).map((e) => '"$e"').join(', ');
  return '// ==MangaStashSource==\n'
      '// {"id": "$id", "name": "$name", "baseUrl": "https://$id.com", '
      '"version": $version, "contract": 1, "hosts": [$hostList]}\n'
      '// ==/MangaStashSource==\n'
      'const source = {};\n';
}

SourceEntry _entry(String id, String name, SourceStatus status) {
  final script = SourceScript.parse(_code(id, name));
  return SourceEntry(
    script: script,
    status: status,
    shipped: status == SourceStatus.custom ? null : script,
  );
}

_MockSource _source(String name, {bool builtIn = false}) {
  final source = _MockSource();
  when(() => source.name).thenReturn(name);
  when(() => source.builtIn).thenReturn(builtIn);
  return source;
}

void main() {
  late _MockSourceRegistry registry;
  late _MockListenSourcesUseCase listenSources;
  late _MockUpdateSourcesUseCase updateSources;
  late BehaviorSubject<List<SourceExternal>> enabled;
  late Map<String, _MockSource> sourcesByName;
  late AddSourceScreenCubit cubit;
  late String? clipboardText;
  late int addedCount;
  late Object? promptError;

  setUpAll(() {
    registerFallbackValue(<SourceExternal>[]);
  });

  setUp(() {
    registry = _MockSourceRegistry();
    listenSources = _MockListenSourcesUseCase();
    updateSources = _MockUpdateSourcesUseCase();
    sourcesByName = {
      'Manga Dex': _source('Manga Dex', builtIn: true),
      'Asura Scans': _source('Asura Scans'),
      'New Site': _source('New Site'),
    };
    enabled = BehaviorSubject.seeded([
      sourcesByName['Manga Dex']!,
      sourcesByName['Asura Scans']!,
    ]);
    when(() => registry.fromName(any())).thenAnswer(
      (invocation) => sourcesByName[invocation.positionalArguments.first],
    );
    when(() => listenSources.sourceStateStream).thenAnswer((_) => enabled);
    when(
      () => updateSources.updateSources(sources: any(named: 'sources')),
    ).thenAnswer((_) async {});

    clipboardText = null;
    addedCount = 0;
    promptError = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            final text = clipboardText;
            return text == null ? null : <String, dynamic>{'text': text};
          }
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            clipboardText = args['text'] as String?;
            return null;
          }
          return null;
        });

    cubit = AddSourceScreenCubit(
      registry: registry,
      listenSourcesUseCase: listenSources,
      updateSourcesUseCase: updateSources,
      promptBuilder: CreatePromptBuilder(
        loadAsset: (path) async {
          if (promptError != null) throw promptError!;
          if (path == CreatePromptBuilder.templateAsset) {
            return 'TARGET={{target_url}}\nEXAMPLE={{example_script}}';
          }
          return '// example-script';
        },
      ),
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await cubit.close();
    await enabled.close();
  });

  Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<AddSourceScreenCubit>.value(
          value: cubit,
          child: AddSourceScreen(onAdded: () => addedCount++),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  List<SourceExternal> capturedSources() {
    return verify(
      () => updateSources.updateSources(sources: captureAny(named: 'sources')),
    ).captured.single as List<SourceExternal>;
  }

  testWidgets('renders form controls and disables Add when script is empty', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('Add source'), findsOneWidget);
    expect(find.byKey(AddSourceScreen.urlKey), findsOneWidget);
    expect(find.byKey(AddSourceScreen.codeKey), findsOneWidget);
    expect(find.text('Generate prompt'), findsOneWidget);
    expect(find.text('Paste script'), findsOneWidget);
    final addButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Add'),
    );
    expect(addButton.onPressed, isNull);
  });

  testWidgets('Generate prompt copies prompt with and without target URL', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Generate prompt'));
    await pumpFrames(tester);

    expect(
      clipboardText,
      'TARGET=${CreatePromptBuilder.defaultTargetUrl}\n'
      'EXAMPLE=// example-script',
    );
    expect(
      find.text('Prompt copied — paste it into any chatbot'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(AddSourceScreen.urlKey),
      'https://new-manga.example',
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Generate prompt'));
    await pumpFrames(tester);

    expect(
      clipboardText,
      'TARGET=https://new-manga.example\nEXAMPLE=// example-script',
    );
  });

  testWidgets('Generate prompt surfaces asset load failure in snackbar', (
    tester,
  ) async {
    promptError = StateError('asset missing');
    await pumpScreen(tester);

    await tester.tap(find.text('Generate prompt'));
    await pumpFrames(tester);

    expect(find.textContaining('asset missing'), findsOneWidget);
  });

  testWidgets('Paste script handles empty, fenced, and raw clipboard text', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Paste script'));
    await pumpFrames(tester);
    expect(find.text('Clipboard is empty'), findsOneWidget);

    final code = _code('new-site', 'New Site');
    clipboardText = 'Here is your source:\n\n```js\n$code```\n\nEnjoy!';
    await tester.tap(find.text('Paste script'));
    await pumpFrames(tester);
    expect(cubit.state.code, code.trim());

    clipboardText = 'raw non-fenced text';
    await tester.tap(find.text('Paste script'));
    await pumpFrames(tester);
    expect(cubit.state.code, 'raw non-fenced text');
  });

  testWidgets(
    'invalid script shows inline error and clears when edited or pasted',
    (tester) async {
      await pumpScreen(tester);

      await tester.enterText(
        find.byKey(AddSourceScreen.codeKey),
        'this is not a script',
      );
      await pumpFrames(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Add'));
      await pumpFrames(tester);

      expect(
        find.text('Script must start with "// ==MangaStashSource==" header'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsNothing);
      verifyNever(() => registry.save(any()));

      await tester.enterText(
        find.byKey(AddSourceScreen.codeKey),
        'edited text',
      );
      await pumpFrames(tester);

      expect(
        find.text('Script must start with "// ==MangaStashSource==" header'),
        findsNothing,
      );

      await tester.tap(find.widgetWithText(TextButton, 'Add'));
      await pumpFrames(tester);
      expect(
        find.text('Script must start with "// ==MangaStashSource==" header'),
        findsOneWidget,
      );

      clipboardText = _code('new-site', 'New Site');
      await tester.tap(find.text('Paste script'));
      await pumpFrames(tester);
      expect(
        find.text('Script must start with "// ==MangaStashSource==" header'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'direct paste of fenced reply extracts script, confirms trust, saves, '
    'enables, and calls onAdded',
    (tester) async {
      final code = _code('new-site', 'New Site', hosts: ['new.com', 'cdn.new']);
      final entry = _entry('new-site', 'New Site', SourceStatus.custom);
      when(() => registry.classify(any())).thenReturn(const NewSource());
      when(() => registry.save(any())).thenAnswer((_) async => entry);
      await pumpScreen(tester);

      await tester.enterText(
        find.byKey(AddSourceScreen.codeKey),
        'Sure!\n```js\n$code```\nDone.',
      );
      await pumpFrames(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Add'));
      await pumpFrames(tester);

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('New Site'), findsOneWidget);
      expect(find.text('Declared hosts (not enforced):'), findsOneWidget);
      expect(find.text('new.com'), findsOneWidget);
      expect(find.text('cdn.new'), findsOneWidget);
      expect(find.text(AddSourceScreen.trustCopy), findsOneWidget);

      await tester.tap(find.text('Add and enable'));
      await pumpFrames(tester);

      verify(() => registry.save(code.trim())).called(1);
      expect(capturedSources().map((e) => e.name), [
        'Manga Dex',
        'Asura Scans',
        'New Site',
      ]);
      expect(addedCount, 1);
    },
  );

  testWidgets('replacing an existing source asks to replace and skips enable', (
    tester,
  ) async {
    final existing = _entry('asura-scans', 'Asura Scans', SourceStatus.shipped);
    final code = _code('asura-scans', 'Asura Scans', version: 2);
    when(() => registry.classify(any())).thenReturn(ReplacesSource(existing));
    when(() => registry.save(any())).thenAnswer((_) async => existing);
    await pumpScreen(tester);

    await tester.enterText(find.byKey(AddSourceScreen.codeKey), code);
    await pumpFrames(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await pumpFrames(tester);

    expect(find.text('Replace Asura Scans?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await pumpFrames(tester);
    verifyNever(() => registry.save(any()));
    expect(addedCount, 0);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await pumpFrames(tester);
    await tester.tap(find.text('Replace'));
    await pumpFrames(tester);

    verify(() => registry.save(code.trim())).called(1);
    verifyNever(
      () => updateSources.updateSources(sources: any(named: 'sources')),
    );
    expect(addedCount, 1);
  });

  testWidgets('rejected save displays inline error and does not call onAdded', (
    tester,
  ) async {
    final code = _code('new-site', 'New Site');
    when(() => registry.classify(any())).thenReturn(const NewSource());
    when(() => registry.save(any())).thenAnswer(
      (_) async => throw const SourceScriptRejected(
        'Name "New Site" is already used by another source',
      ),
    );
    await pumpScreen(tester);

    await tester.enterText(find.byKey(AddSourceScreen.codeKey), code);
    await pumpFrames(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await pumpFrames(tester);
    await tester.tap(find.text('Add and enable'));
    await pumpFrames(tester);

    expect(
      find.text('Name "New Site" is already used by another source'),
      findsOneWidget,
    );
    expect(addedCount, 0);
  });

  testWidgets('double-tap on Add does not double-save while save is pending', (
    tester,
  ) async {
    final code = _code('new-site', 'New Site');
    final entry = _entry('new-site', 'New Site', SourceStatus.custom);
    final saveCompleter = Completer<SourceEntry>();
    when(() => registry.classify(any())).thenReturn(const NewSource());
    when(() => registry.save(any())).thenAnswer((_) => saveCompleter.future);
    await pumpScreen(tester);

    await tester.enterText(find.byKey(AddSourceScreen.codeKey), code);
    await pumpFrames(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await pumpFrames(tester);
    await tester.tap(find.text('Add and enable'));
    await pumpFrames(tester);

    // Add button is disabled while saving is in flight.
    final addButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Add'),
    );
    expect(addButton.onPressed, isNull);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await pumpFrames(tester);
    expect(find.byType(AlertDialog), findsNothing);

    saveCompleter.complete(entry);
    await pumpFrames(tester);

    verify(() => registry.save(code.trim())).called(1);
    expect(addedCount, 1);
  });

  testWidgets(
    'inline error banner stays visible when scrolled down on a long script',
    (tester) async {
      await pumpScreen(tester);

      final longInvalidScript = List.filled(120, '// line of code').join('\n');
      await tester.enterText(
        find.byKey(AddSourceScreen.codeKey),
        longInvalidScript,
      );
      await pumpFrames(tester);

      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await pumpFrames(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Add'));
      await pumpFrames(tester);

      final banner = find.text(
        'Script must start with "// ==MangaStashSource==" header',
      );
      expect(banner, findsOneWidget);
      final appBarBottom = tester.getRect(find.byType(AppBar)).bottom;
      final bannerRect = tester.getRect(banner);
      expect(bannerRect.top, greaterThanOrEqualTo(appBarBottom));
      expect(bannerRect.bottom, lessThanOrEqualTo(600));
    },
  );
}
