// StatisticManager: the counting rules of the Statistic page (#298), on an
// in-memory database with the real library and history managers.
//
// Run with: fvm flutter test test/manager/statistic_manager_test.dart
// Run it also with TZ=Europe/Berlin: one test crosses a change to summer time.
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:domain_manga/src/manager/history_manager.dart';
import 'package:domain_manga/src/manager/library_manager.dart';
import 'package:domain_manga/src/manager/statistic_manager.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import '../mock/mock_sources.dart';

class _MockLogBox extends Mock implements analytics.LogBox {}

void main() {
  final testSources = shippedSources();
  late AppDatabase db;
  late LibraryDao libraryDao;
  late MangaDao mangaDao;
  late ChapterDao chapterDao;
  late TagDao tagDao;
  late BehaviorSubject<List<SourceExternal>> enabledSources;
  late LibraryManager libraryManager;
  late StatisticManager manager;
  late DateTime now;
  late int nextTagId;
  late _MockLogBox logBox;
  late analytics.MemoryStorage logs;

  setUp(() {
    logBox = _MockLogBox();
    logs = analytics.MemoryStorage();
    when(
      () => logBox.storage,
    ).thenReturn(analytics.Storage(liveDataStorage: logs));
    db = AppDatabase(executor: MemoryExecutor());
    libraryDao = LibraryDao(db);
    mangaDao = MangaDao(db);
    chapterDao = ChapterDao(db);
    tagDao = TagDao(db);
    enabledSources = BehaviorSubject.seeded(testSources);
    now = DateTime(2026, 12, 23, 10);
    nextTagId = 1;
    final sources = _FakeListenSources(enabledSources);
    libraryManager = LibraryManager(
      libraryDao: libraryDao,
      listenSourcesUseCase: sources,
    );
    manager = StatisticManager(
      log: logBox,
      libraryDao: libraryDao,
      listenMangaFromLibraryUseCase: libraryManager,
      listenReadHistoryUseCase: HistoryManager(
        historyDao: HistoryDao(db),
        listenSourcesUseCase: sources,
      ),
      clock: () => now,
    );
  });

  tearDown(() async {
    await libraryManager.dispose();
    await enabledSources.close();
    await db.close();
  });

  Future<void> addTitle(
    String id, {
    String source = 'Manga Dex',
    String? status,
    List<String> tags = const [],
    bool isInLibrary = true,
  }) async {
    await mangaDao.adds(
      values: {
        MangaTablesCompanion(
          id: Value(id),
          title: Value(id),
          webUrl: Value('url_$id'),
          source: Value(source),
          status: Value(status),
        ): [],
      },
    );
    for (final name in tags) {
      final tagId = nextTagId++;
      await tagDao.adds(
        values: [
          TagTablesCompanion(
            id: Value(tagId),
            tagId: Value('tag_$tagId'),
            name: Value(name),
            source: Value('${source}_$tagId'),
          ),
        ],
      );
      await tagDao.attach(mangaId: id, tagId: tagId);
    }
    if (isInLibrary) await libraryDao.add(id);
  }

  Future<void> addChapter(
    String mangaId,
    String? number, {
    DateTime? readAt,
    String language = 'en',
    String? id,
  }) {
    id ??= '${mangaId}_${number}_$language';
    return chapterDao.adds(
      values: {
        ChapterTablesCompanion(
          id: Value(id),
          mangaId: Value(mangaId),
          chapter: Value(number),
          translatedLanguage: Value(language),
          webUrl: Value('url_$id'),
          lastReadAt: Value(readAt),
        ): [],
      },
    );
  }

  /// The numbers once every query has answered.
  Future<Statistic> read() async {
    late Statistic result;
    final subscription = manager.statisticStream.listen((e) => result = e);
    await pumpEventQueue();
    await subscription.cancel();
    return result;
  }

  test('an empty database gives only zeros', () async {
    expect(
      await read(),
      Statistic(
        today: DateTime(2026, 12, 23),
        chaptersRead: 0,
        readsPerDay: List.filled(30, 0),
        streak: 0,
        titles: 0,
        libraryChaptersRead: 0,
        chaptersLeft: 0,
        sources: const [],
        statuses: const [],
        tags: const [],
      ),
    );
  });

  group('reading', () {
    test('7 and 30 days are calendar days that include today', () async {
      await addTitle('a');
      await addChapter('a', '1', readAt: DateTime(2026, 12, 23));
      await addChapter('a', '2', readAt: DateTime(2026, 12, 17));
      await addChapter('a', '3', readAt: DateTime(2026, 12, 16, 23, 59));
      await addChapter('a', '4', readAt: DateTime(2026, 11, 24));
      await addChapter('a', '5', readAt: DateTime(2026, 11, 23, 23, 59));

      final result = await read();

      expect(result.chaptersRead, 5);
      expect(result.last7Days, 2);
      expect(result.last30Days, 4);
      expect(result.readsPerDay, hasLength(30));
      expect(result.readsPerDay.first, 1);
      expect(result.readsPerDay.last, 1);
      expect(result.busiestDay, 1);
      expect(result.firstDay, DateTime(2026, 11, 24));
    });

    test('one chapter in two languages counts once, on its latest day', () async {
      await addTitle('a');
      await addChapter('a', '1', readAt: DateTime(2026, 12, 20, 9));
      await addChapter(
        'a',
        '1',
        readAt: DateTime(2026, 12, 10, 9),
        language: 'fr',
      );

      final result = await read();

      expect(result.chaptersRead, 1);
      expect(result.last30Days, 1);
      expect(result.readsPerDay[29 - 3], 1);
    });

    test('the same chapter number of two titles counts twice', () async {
      await addTitle('a');
      await addTitle('b');
      await addChapter('a', '1', readAt: now);
      await addChapter('b', '1', readAt: now);

      expect((await read()).chaptersRead, 2);
    });

    test('chapters without a number count on their own', () async {
      await addTitle('a');
      await addChapter('a', null, readAt: now, id: 'x');
      await addChapter('a', null, readAt: now, id: 'y');
      await addChapter('a', null, id: 'z');

      final result = await read();

      expect(result.chaptersRead, 2);
      expect(result.libraryChaptersRead, 2);
      expect(result.chaptersLeft, 1);
    });

    test('a title outside the library counts for reading only', () async {
      await addTitle('a', isInLibrary: false);
      await addChapter('a', '1', readAt: now);

      final result = await read();

      expect(result.chaptersRead, 1);
      expect(result.titles, 0);
      expect(result.libraryChaptersRead, 0);
      expect(result.sources, isEmpty);
    });

    test('a date in the future counts in the total only', () async {
      await addTitle('a');
      await addChapter('a', '1', readAt: DateTime(2026, 12, 25));

      final result = await read();

      expect(result.chaptersRead, 1);
      expect(result.last30Days, 0);
      expect(result.streak, 0);
    });

    for (final (days, streak) in [
      ([21, 22, 23], 3),
      ([21, 22], 2),
      ([20, 21], 0),
      ([21, 23], 1),
    ]) {
      test('December $days gives a streak of $streak', () async {
        await addTitle('a');
        for (final day in days) {
          await addChapter('a', '$day', readAt: DateTime(2026, 12, day, 12));
        }

        expect((await read()).streak, streak);
      });
    }

    test('a streak can be longer than the 30 days', () async {
      await addTitle('a');
      for (var i = 0; i < 40; i++) {
        await addChapter('a', '$i', readAt: DateTime(2026, 12, 23 - i, 9));
      }

      expect((await read()).streak, 40);
    });

    test('no day is lost when the clocks change', () async {
      now = DateTime(2026, 4, 5, 10);
      await addTitle('a');
      for (var i = 0; i < 30; i++) {
        await addChapter('a', '$i', readAt: DateTime(2026, 4, 5 - i, 12));
      }

      final result = await read();

      expect(result.readsPerDay, List.filled(30, 1));
      expect(result.streak, 30);
    });
  });

  group('library', () {
    test('chapters read and left', () async {
      await addTitle('a');
      await addTitle('b');
      for (var i = 0; i < 10; i++) {
        await addChapter('a', '$i', readAt: i < 3 ? now : null);
      }
      for (var i = 0; i < 5; i++) {
        await addChapter('b', '$i');
      }

      final result = await read();

      expect(result.titles, 2);
      expect(result.libraryChaptersRead, 3);
      expect(result.chaptersLeft, 12);
    });

    test('sources are sorted by count, then by name', () async {
      await addTitle('a', source: 'Weeb Central');
      await addTitle('b', source: 'Asura Scans');
      await addTitle('c', source: 'Manga Dex');
      await addTitle('d', source: 'Manga Dex');

      expect((await read()).sources, const [
        StatisticCount('Manga Dex', 2),
        StatisticCount('Asura Scans', 1),
        StatisticCount('Weeb Central', 1),
      ]);
    });

    test('sources with another letter case are other sources', () async {
      enabledSources.add([...testSources, _NamedSource('manga dex')]);
      await addTitle('a', source: 'Manga Dex');
      await addTitle('b', source: 'manga dex');

      expect((await read()).sources, const [
        StatisticCount('Manga Dex', 1),
        StatisticCount('manga dex', 1),
      ]);
    });

    test('merges the spellings of a status', () async {
      const statuses = [
        'Complete',
        'completed',
        ' Completed ',
        'Canceled',
        'Cancelled',
        null,
        '',
      ];
      for (final (index, status) in statuses.indexed) {
        await addTitle('title_$index', status: status);
      }

      expect((await read()).statuses, const [
        StatisticCount('Completed', 3),
        StatisticCount('Cancelled', 2),
        StatisticCount('Unknown', 2),
      ]);
    });

    test('a tag counts once per title, over all spellings', () async {
      await addTitle('a', tags: ['Action', 'action', 'Slice of Life']);
      await addTitle('b', source: 'Asura Scans', tags: [' Action ']);
      await addTitle('c', source: 'Asura Scans', tags: ['Slice of life']);

      expect((await read()).tags, const [
        StatisticCount('Action', 2),
        StatisticCount('Slice of Life', 2),
      ]);
    });

    test('shows at most five tags', () async {
      await addTitle('a', tags: ['F', 'E', 'D', 'C', 'B', 'A']);

      expect((await read()).tags.map((e) => e.name), ['A', 'B', 'C', 'D', 'E']);
    });
  });

  test('a switched-off source does not count until it is on again', () async {
    await addTitle('a', tags: ['Drama']);
    await addTitle('b', source: 'Asura Scans', tags: ['Action']);
    await addChapter('a', '1');
    await addChapter('b', '1', readAt: now);
    await addChapter('b', '2');

    late Statistic result;
    final subscription = manager.statisticStream.listen((e) => result = e);
    await pumpEventQueue();
    final all = result;

    enabledSources.add(
      testSources.where((e) => e.name != 'Asura Scans').toList(),
    );
    await pumpEventQueue();

    expect(result.chaptersRead, 0);
    expect(result.streak, 0);
    expect(result.titles, 1);
    expect(result.libraryChaptersRead, 0);
    expect(result.chaptersLeft, 1);
    expect(result.sources, const [StatisticCount('Manga Dex', 1)]);
    expect(result.tags, const [StatisticCount('Drama', 1)]);

    enabledSources.add(testSources);
    await pumpEventQueue();

    expect(result, all);
    expect(all.chaptersRead, 1);
    expect(all.chaptersLeft, 2);
    await subscription.cancel();
  });

  test('reading a chapter updates an open stream', () async {
    await addTitle('a');
    await addChapter('a', '1');
    late Statistic result;
    final subscription = manager.statisticStream.listen((e) => result = e);
    await pumpEventQueue();
    expect(result.chaptersLeft, 1);

    await chapterDao.updateLastRead(chapterId: 'a_1_en', at: now);
    await pumpEventQueue();

    expect(result.chaptersRead, 1);
    expect(result.last7Days, 1);
    expect(result.streak, 1);
    expect(result.libraryChaptersRead, 1);
    expect(result.chaptersLeft, 0);
    await subscription.cancel();
  });

  test('adding and removing a title updates an open stream', () async {
    await addTitle('a', isInLibrary: false);
    await addChapter('a', '1');
    late Statistic result;
    final subscription = manager.statisticStream.listen((e) => result = e);
    await pumpEventQueue();
    expect(result.titles, 0);
    expect(result.chaptersLeft, 0);

    await libraryDao.add('a');
    await pumpEventQueue();
    expect(result.titles, 1);
    expect(result.chaptersLeft, 1);

    await libraryDao.remove('a');
    await pumpEventQueue();
    expect(result.titles, 0);
    expect(result.chaptersLeft, 0);
    await subscription.cancel();
  });

  test('a database error reaches the page and the log', () async {
    await db.customStatement('DROP TABLE chapter_tables');

    await expectLater(manager.statisticStream, emitsError(anything));

    expect(
      logs.data.whereType<analytics.LogEntryModel>().map((e) => e.message),
      contains('Failed to compute the statistics'),
    );
  });
}

class _NamedSource extends Fake implements SourceExternal {
  _NamedSource(this.name);

  @override
  final String name;
}

class _FakeListenSources implements ListenSourcesUseCase {
  _FakeListenSources(this._sources);

  final BehaviorSubject<List<SourceExternal>> _sources;

  @override
  ValueStream<List<SourceExternal>> get sourceStateStream => _sources.stream;
}
