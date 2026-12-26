/// Widget tests for SourceListScreen (issue #115, spec §8): the rows (MangaDex
/// toggle-only plus one row per script entry with a status chip), the delete
/// and reset confirmations, and the app-bar "Add source" navigation callback.
///
/// Run: `cd module/ui/ui_more && fvm flutter test test/src/source_list_screen`.
/// Interactions are followed by [pumpFrames] instead of pumpAndSettle, which
/// times out while something on the screen loads (see CLAUDE.md).
import 'dart:async';

import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_more/src/source_list_screen/source_list_screen.dart';
import 'package:ui_more/src/source_list_screen/source_list_screen_cubit.dart';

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
      'function searchUrl() {}\n';
}

SourceEntry _entry(
  String id,
  String name,
  SourceStatus status, {
  String? code,
}) {
  final script = SourceScript.parse(code ?? _code(id, name));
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
  late BehaviorSubject<List<SourceEntry>> entries;
  late BehaviorSubject<List<SourceExternal>> enabled;
  late Map<String, _MockSource> sourcesByName;
  late SourceListScreenCubit cubit;
  late List<String> edited;
  late int addTapped;

  final shipped = [
    _entry('asura-scans', 'Asura Scans', SourceStatus.shipped),
    _entry('weeb-central', 'Weeb Central', SourceStatus.shipped),
    _entry('manga-katana', 'Manga Katana', SourceStatus.shipped),
    _entry('manhua-plus', 'Manhua Plus', SourceStatus.shipped),
  ];

  setUpAll(() {
    registerFallbackValue(<SourceExternal>[]);
  });

  setUp(() {
    registry = _MockSourceRegistry();
    listenSources = _MockListenSourcesUseCase();
    updateSources = _MockUpdateSourcesUseCase();
    entries = BehaviorSubject.seeded(shipped);
    sourcesByName = {
      'Manga Dex': _source('Manga Dex', builtIn: true),
      for (final name in [
        'Asura Scans',
        'Weeb Central',
        'Manga Katana',
        'Manhua Plus',
        'My Site',
        'New Site',
      ])
        name: _source(name),
    };
    enabled = BehaviorSubject.seeded([
      for (final name in ['Manga Dex', 'Asura Scans', 'Weeb Central'])
        sourcesByName[name]!,
    ]);
    when(() => registry.entries).thenAnswer((_) => entries.stream);
    when(() => registry.values).thenReturn(sourcesByName.values.toList());
    when(() => registry.fromName(any())).thenAnswer(
      (invocation) => sourcesByName[invocation.positionalArguments.first],
    );
    when(() => listenSources.sourceStateStream).thenAnswer((_) => enabled);
    when(
      () => updateSources.updateSources(sources: any(named: 'sources')),
    ).thenAnswer((_) async {});

    edited = [];
    addTapped = 0;

    cubit = SourceListScreenCubit(
      registry: registry,
      listenSourcesUseCase: listenSources,
      updateSourcesUseCase: updateSources,
    );
  });

  tearDown(() async {
    await cubit.close();
    await entries.close();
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
        home: BlocProvider<SourceListScreenCubit>.value(
          value: cubit,
          child: SourceListScreen(
            onTapEdit: edited.add,
            onTapAdd: () => addTapped++,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
  }

  /// Adds the custom 'my-site' entry (enabled) to the registry streams.
  void withCustomEntry() {
    entries.add([
      ...shipped,
      _entry('my-site', 'My Site', SourceStatus.custom),
    ]);
    enabled.add([...enabled.value, sourcesByName['My Site']!]);
  }

  List<SourceExternal> capturedSources() {
    return verify(
          () => updateSources.updateSources(
            sources: captureAny(named: 'sources'),
          ),
        ).captured.single
        as List<SourceExternal>;
  }

  testWidgets('shows the 4 shipped entries and MangaDex', (tester) async {
    await pumpScreen(tester);

    for (final name in [
      'Manga Dex',
      'Asura Scans',
      'Weeb Central',
      'Manga Katana',
      'Manhua Plus',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Built-in'), findsNWidgets(4));
    // Only enabled sources have their switch on.
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches, hasLength(5));
    expect(switches.where((e) => e.value), hasLength(3));
  });

  testWidgets('a modified entry shows the Modified chip', (tester) async {
    entries.add([
      _entry('asura-scans', 'Asura Scans', SourceStatus.modified),
      ...shipped.skip(1),
    ]);
    await pumpScreen(tester);

    expect(find.text('Modified'), findsOneWidget);
    expect(find.text('Built-in'), findsNWidgets(3));
  });

  testWidgets('tapping a row opens the editor with the source id', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Weeb Central'));
    await pumpFrames(tester);

    expect(edited, ['weeb-central']);
  });

  testWidgets('toggling a source persists the enabled names', (tester) async {
    await pumpScreen(tester);

    // Manga Katana is disabled; switch it on.
    await tester.tap(find.byType(Switch).at(3));
    await pumpFrames(tester);

    expect(capturedSources().map((e) => e.name), [
      'Manga Dex',
      'Asura Scans',
      'Weeb Central',
      'Manga Katana',
    ]);
  });

  testWidgets('delete confirms, then deletes and disables the source', (
    tester,
  ) async {
    when(() => registry.delete('my-site')).thenAnswer((_) async {});
    withCustomEntry();
    await pumpScreen(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpFrames(tester);
    await tester.tap(find.text('Delete'));
    await pumpFrames(tester);

    expect(
      find.text(
        'Delete My Site? Its library, history and chapters are kept and come '
        'back if you add a source with the same name.',
      ),
      findsOneWidget,
    );
    verifyNever(() => registry.delete(any()));

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    await pumpFrames(tester);

    verify(() => registry.delete('my-site')).called(1);
    expect(capturedSources().map((e) => e.name), [
      'Manga Dex',
      'Asura Scans',
      'Weeb Central',
    ]);
  });

  testWidgets('cancelling the delete dialog deletes nothing', (tester) async {
    withCustomEntry();
    await pumpScreen(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpFrames(tester);
    await tester.tap(find.text('Delete'));
    await pumpFrames(tester);
    await tester.tap(find.text('Cancel'));
    await pumpFrames(tester);

    verifyNever(() => registry.delete(any()));
  });

  testWidgets('reset confirms, then restores the built-in script', (
    tester,
  ) async {
    when(() => registry.reset('asura-scans')).thenAnswer((_) async {});
    entries.add([
      _entry('asura-scans', 'Asura Scans', SourceStatus.modified),
      ...shipped.skip(1),
    ]);
    await pumpScreen(tester);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await pumpFrames(tester);
    await tester.tap(find.text('Reset to built-in'));
    await pumpFrames(tester);
    verifyNever(() => registry.reset(any()));

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Reset'),
      ),
    );
    await pumpFrames(tester);

    verify(() => registry.reset('asura-scans')).called(1);
  });

  testWidgets(
    'tapping Add source calls onTapAdd without reading clipboard or showing '
    'a snackbar or dialog',
    (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.byTooltip('Add source'));
      await pumpFrames(tester);

      expect(addTapped, 1);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      verifyNever(() => registry.save(any()));
    },
  );

  testWidgets('two fast switches keep both changes', (tester) async {
    final gate = Completer<void>();
    when(
      () => updateSources.updateSources(sources: any(named: 'sources')),
    ).thenAnswer((_) => gate.future);

    final first = cubit.toggle(name: 'Asura Scans', enabled: false);
    final second = cubit.toggle(name: 'Weeb Central', enabled: false);
    gate.complete();
    await Future.wait([first, second]);

    final calls = verify(
      () => updateSources.updateSources(sources: captureAny(named: 'sources')),
    ).captured.cast<List<SourceExternal>>();
    expect(calls.last.map((e) => e.name), ['Manga Dex']);
  });

  testWidgets('a failed save goes back', (tester) async {
    when(
      () => updateSources.updateSources(sources: any(named: 'sources')),
    ).thenAnswer((_) async => throw Exception('disk full'));

    await cubit.toggle(name: 'Asura Scans', enabled: false);

    expect(cubit.state.enabledNames, {
      'Manga Dex',
      'Asura Scans',
      'Weeb Central',
    });
    expect(cubit.state.message, contains('disk full'));
  });

  group('overlapping saves', () {
    late List<Completer<void>> gates;
    late List<List<SourceExternal>> saved;

    /// Lets the source stream deliver its events.
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    setUp(() async {
      gates = [];
      saved = [];
      // Each save waits for its own gate, then publishes its list.
      when(
        () => updateSources.updateSources(sources: any(named: 'sources')),
      ).thenAnswer((invocation) {
        final sources =
            invocation.namedArguments[#sources] as List<SourceExternal>;
        final gate = Completer<void>();
        gates.add(gate);
        saved.add(sources);
        return gate.future.then((_) => enabled.add(sources));
      });
      enabled.add([...enabled.value, sourcesByName['Manga Katana']!]);
      await settle();
    });

    test('a save that ends does not bring a source back', () async {
      final first = cubit.toggle(name: 'Asura Scans', enabled: false);
      final second = cubit.toggle(name: 'Weeb Central', enabled: false);
      gates[0].complete();
      await first;
      await settle();

      final third = cubit.toggle(name: 'Manga Katana', enabled: false);
      gates[1].complete();
      gates[2].complete();
      await Future.wait([second, third]);
      await settle();

      expect(saved.last.map((e) => e.name), ['Manga Dex']);
      expect(cubit.state.enabledNames, {'Manga Dex'});
    });

    test('a failed save keeps the change of the next one', () async {
      final first = cubit.toggle(name: 'Asura Scans', enabled: false);
      final second = cubit.toggle(name: 'Weeb Central', enabled: false);
      gates[0].completeError(Exception('disk full'));
      await first;
      await settle();

      expect(cubit.state.enabledNames, {'Manga Dex', 'Manga Katana'});
      expect(cubit.state.message, contains('disk full'));

      gates[1].complete();
      await second;
      await settle();

      expect(cubit.state.enabledNames, {'Manga Dex', 'Manga Katana'});
    });
  });
}
