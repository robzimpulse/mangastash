// Tests for SearchMangaScreen's DefaultTabController key (issue #221):
// sources can change while the screen is mounted; without recreating the
// controller for the new length (ValueKey on state.sources.length) the
// TabBar/TabBarView length mismatch throws during the rebuild.
//
// Run: fvm flutter test test/src/search_manga_screen/search_manga_screen_test.dart
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_browse/src/search_manga_screen/search_manga_screen.dart';
import 'package:ui_browse/src/search_manga_screen/search_manga_screen_cubit.dart';

import '../../mock/mock.dart';

class _MockListenSourcesUseCase extends Mock implements ListenSourcesUseCase {}

class _NullCacheManager extends Mock implements ImagesCacheManager {}

void main() {
  late _MockListenSourcesUseCase listenSourcesUseCase;
  late BehaviorSubject<List<SourceExternal>> sourcesSubject;

  setUp(() {
    sourcesSubject = BehaviorSubject<List<SourceExternal>>();
    listenSourcesUseCase = _MockListenSourcesUseCase();
    when(
      () => listenSourcesUseCase.sourceStateStream,
    ).thenAnswer((_) => sourcesSubject);
  });

  tearDown(() => sourcesSubject.close());

  testWidgets('sources changing while mounted does not crash the tabs (#221)', (
    tester,
  ) async {
    final one = FakeScrapedSourceExternal();
    final two = FakeScrapedSourceExternal();
    final three = FakeScrapedSourceExternal();
    sourcesSubject.add([one, two]);

    final cubit = SearchMangaScreenCubit(
      listenSourceUseCase: listenSourcesUseCase,
      listenSearchParameterUseCase: mockListenSearchParameterUseCase(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: SearchMangaScreen(
            imagesCacheManager: _NullCacheManager(),
            widgetBuilder: (source, cubit) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
    // Let the two-tab layout fully build before changing the count.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // A third source joins while mounted: the keyed DefaultTabController
    // recreates itself for the new length.
    sourcesSubject.add([one, two, three]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
  });
}
