// Shared mocktail mocks for ui_browse cubit tests.
//
// Mocks the domain_manga use cases and stream sources the cubits consume, so
// each cubit test constructs its subject without the real service locator.
// Stream-returning mocks are wired through [streamMocks]/[stubStreams] style
// helpers below; use them from tests via the `mock*()` factories.
//
// Keep this file free of test logic — it only declares types and default
// stubs (empty streams, sealed BehaviorSubjects). FakeScrapedSourceExternal
// implements the document-free SourceExternal contract (issue #115).
import 'package:core_analytics/core_analytics.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import 'package:ui_browse/src/search_manga_screen/search_manga_screen_cubit.dart';
import 'package:ui_browse/src/search_manga_screen/search_manga_screen_state.dart';

/// Scraped (non built-in) source double: metadata only (name and base URL
/// are configurable), URL builders return fixed URLs and every page hook
/// throws UnimplementedError. Cubit tests use it where a non-MangaDex source
/// is needed; no test here may reach a page hook.
class FakeScrapedSourceExternal implements SourceExternal {
  FakeScrapedSourceExternal({
    this.name = 'Scraped Example',
    this.baseUrl = 'https://scraped.example.com',
    this.hosts = const [],
    this.filters,
  });

  @override
  final String baseUrl;

  @override
  String get iconUrl => '$baseUrl/favicon.ico';

  @override
  final String name;

  /// Hosts the source still serves (issue #206); a moved-host URL makes the
  /// moved predicate fire for manga whose webUrl is stored on it.
  @override
  final List<String> hosts;

  @override
  final SourceFilters? filters;

  @override
  bool get builtIn => false;

  @override
  Future<String> searchUrl({required SearchMangaParameter parameter}) async {
    return '$baseUrl/browse';
  }

  @override
  Future<SearchResultScrapped> search({
    required String url,
    String? searchTerm,
    bool useCache = true,
  }) => throw UnimplementedError();

  @override
  Future<MangaScrapped> manga({required String url, bool useCache = true}) =>
      throw UnimplementedError();

  @override
  Future<String> chaptersUrl({required String webUrl}) async => webUrl;

  @override
  Future<List<ChapterScrapped>> chapters({
    required String url,
    bool useCache = true,
  }) => throw UnimplementedError();

  @override
  Future<List<String>> images({required String url, bool useCache = true}) =>
      throw UnimplementedError();

  @override
  Future<String> tagsUrl() async => '$baseUrl/browse';

  @override
  Future<List<TagScrapped>> tags({
    required String url,
    bool useCache = true,
  }) => throw UnimplementedError();
}

class MockSourceRegistry extends Mock implements SourceRegistry {}

/// Binds a registry double resolving MangaDex plus [sources] to the static
/// `Sources` facade (what `Uri.source` and `Sources.fromName` read), and
/// unbinds it when the current test ends.
void bindSources(List<SourceExternal> sources) {
  final registry = MockSourceRegistry();
  when(
    () => registry.values,
  ).thenReturn([MangaDexSourceExternal(), ...sources]);
  Sources.bind(registry);
  addTearDown(() => Sources.unbind(registry));
}

class MockSearchMangaUseCase extends Mock implements SearchMangaUseCase {}

class MockGetMangaUseCase extends Mock implements GetMangaUseCase {}

class MockGetChapterUseCase extends Mock implements GetChapterUseCase {}

class MockSearchChapterUseCase extends Mock implements SearchChapterUseCase {}

class MockUpdateChapterUseCase extends Mock implements UpdateChapterUseCase {}

class MockGetNeighbourChapterUseCase extends Mock
    implements GetNeighbourChapterUseCase {}

class MockGetAllChapterUseCase extends Mock implements GetAllChapterUseCase {}

class MockPrefetchMangaUseCase extends Mock implements PrefetchMangaUseCase {}

class MockPrefetchChapterUseCase extends Mock
    implements PrefetchChapterUseCase {}

class MockDownloadUseCase extends Mock implements DownloadUseCase {}

/// Stubbed [DownloadUseCase] with an empty downloading-chapters stream.
MockDownloadUseCase mockDownloadUseCase() {
  final mock = MockDownloadUseCase();
  when(
    () => mock.downloadingChapterIdsStream,
  ).thenAnswer((_) => const Stream.empty());
  return mock;
}

class MockListenSettingDownloadedOnlyUseCase extends Mock
    implements ListenSettingDownloadedOnlyUseCase {}

/// Stubbed [ListenSettingDownloadedOnlyUseCase]; the setting is off, or
/// follows [state].
MockListenSettingDownloadedOnlyUseCase mockListenSettingDownloadedOnlyUseCase([
  BehaviorSubject<bool>? state,
]) {
  final mock = MockListenSettingDownloadedOnlyUseCase();
  final subject = state ?? BehaviorSubject.seeded(false);
  when(() => mock.downloadedOnlyState).thenAnswer((_) => subject);
  return mock;
}

class MockListenDownloadedMangaUseCase extends Mock
    implements ListenDownloadedMangaUseCase {}

/// Stubbed [ListenDownloadedMangaUseCase] that reports [ids], or nothing.
MockListenDownloadedMangaUseCase mockListenDownloadedMangaUseCase([
  Stream<Set<String>> ids = const Stream.empty(),
]) {
  final mock = MockListenDownloadedMangaUseCase();
  when(() => mock.execute()).thenAnswer((_) => ids);
  return mock;
}

class MockAddToLibraryUseCase extends Mock implements AddToLibraryUseCase {}

class MockRemoveFromLibraryUseCase extends Mock
    implements RemoveFromLibraryUseCase {}

class MockGetTagsUseCase extends Mock implements GetTagsUseCase {}

class MockRecrawlUseCase extends Mock implements RecrawlUseCase {}

class MockListenMangaFromLibraryUseCase extends Mock
    implements ListenMangaFromLibraryUseCase {}

class MockListenPrefetchUseCase extends Mock implements ListenPrefetchUseCase {}

class MockListenSearchParameterUseCase extends Mock
    implements ListenSearchParameterUseCase {}

class MockListenReadHistoryUseCase extends Mock
    implements ListenReadHistoryUseCase {}

class MockListenDownloadedChapterUseCase extends Mock
    implements ListenDownloadedChapterUseCase {}

class MockListenPrefetchChapterConfig extends Mock
    implements ListenPrefetchChapterConfig {}

class MockListenSourcesUseCase extends Mock implements ListenSourcesUseCase {}

class MockGetMangaFromUrlUseCase extends Mock
    implements GetMangaFromUrlUseCase {}

class MockLogBox extends Mock implements LogBox {}

/// [LogBox] over an in-memory storage. `LogBox.log` is an extension method, so
/// only `storage` can be stubbed; read the entries from
/// `logBox.storage.liveStorage.data`.
MockLogBox mockLogBox() {
  final mock = MockLogBox();
  final storage = Storage(liveDataStorage: MemoryStorage());
  when(() => mock.storage).thenReturn(storage);
  return mock;
}

class MockSearchMangaScreenCubit extends Mock
    implements SearchMangaScreenCubit {}

/// Stubbed, no-op [ListenMangaFromLibraryUseCase] (empty streams).
MockListenMangaFromLibraryUseCase mockListenMangaFromLibraryUseCase() {
  final mock = MockListenMangaFromLibraryUseCase();
  when(
    () => mock.libraryStateStream,
  ).thenAnswer((_) => const Stream.empty());
  when(() => mock.libraryMangaIds).thenAnswer((_) => const Stream.empty());
  return mock;
}

/// Stubbed [ListenPrefetchUseCase] (empty streams).
MockListenPrefetchUseCase mockListenPrefetchUseCase() {
  final mock = MockListenPrefetchUseCase();
  when(() => mock.mangaIdsStream).thenAnswer((_) => const Stream.empty());
  when(() => mock.chapterIdsStream).thenAnswer((_) => const Stream.empty());
  return mock;
}

/// Stubbed [ListenSearchParameterUseCase] (sealed ValueStream: valueOrNull
/// is null, so cubits keep their initialState parameter).
MockListenSearchParameterUseCase mockListenSearchParameterUseCase() {
  final mock = MockListenSearchParameterUseCase();
  when(() => mock.searchParameterState).thenAnswer(
    (_) => BehaviorSubject<SearchMangaParameter>(),
  );
  return mock;
}

/// Stubbed [ListenReadHistoryUseCase] (empty stream).
MockListenReadHistoryUseCase mockListenReadHistoryUseCase() {
  final mock = MockListenReadHistoryUseCase();
  when(
    () => mock.readHistoryStream,
  ).thenAnswer((_) => const Stream.empty());
  return mock;
}

/// Stubbed [ListenPrefetchChapterConfig] (sealed ValueStreams).
MockListenPrefetchChapterConfig mockListenPrefetchChapterConfig() {
  final mock = MockListenPrefetchChapterConfig();
  when(() => mock.numOfPrefetchedPrevChapter).thenAnswer(
    (_) => BehaviorSubject<int>(),
  );
  when(() => mock.numOfPrefetchedNextChapter).thenAnswer(
    (_) => BehaviorSubject<int>(),
  );
  return mock;
}

/// Stubbed [ListenSourcesUseCase] (sealed ValueStream: valueOrNull is null).
MockListenSourcesUseCase mockListenSourcesUseCase() {
  final mock = MockListenSourcesUseCase();
  when(() => mock.sourceStateStream).thenAnswer(
    (_) => BehaviorSubject<List<SourceExternal>>(),
  );
  return mock;
}

/// Stubbed [MockSearchMangaScreenCubit] parent for grid-widget tests.
MockSearchMangaScreenCubit mockSearchMangaScreenCubit() {
  final mock = MockSearchMangaScreenCubit();
  when(() => mock.stream).thenAnswer((_) => const Stream.empty());
  when(() => mock.state).thenReturn(SearchMangaScreenState());
  return mock;
}
