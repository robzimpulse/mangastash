// LibraryUpdateManager: loads and stores the setting, and queues a chapter
// check for each library title that is due (#299).
//
// Run with: fvm flutter test test/manager/library_update_manager_test.dart
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/manager/library_update_manager.dart';
import 'package:domain_manga/src/model/library_update_setting.dart';
import 'package:domain_manga/src/use_case/prefetch/prefetch_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/source/listen_sources_use_case.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

import '../mock/mock_sources.dart';

class _MockLogBox extends Mock implements analytics.LogBox {}

class _FakeStorage extends Fake implements SharedPreferencesAsync {
  final Map<String, Object> values = {};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<int?> getInt(String key) async => values[key] as int?;

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<void> setInt(String key, int value) async => values[key] = value;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

class _FakeSources implements ListenSourcesUseCase {
  @override
  final BehaviorSubject<List<SourceExternal>> sourceStateStream =
      BehaviorSubject.seeded([mockScrapedSource(name: 'Asura Scans')]);
}

class _FakePrefetch implements PrefetchChapterUseCase {
  final List<String> ids = [];

  @override
  void prefetchChapters({
    required String mangaId,
    required SourceExternal source,
  }) => ids.add(mangaId);

  @override
  void prefetchChapter({
    required String mangaId,
    required String chapterId,
    required SourceExternal source,
  }) => throw UnimplementedError();
}

class _BrokenLibraryDao extends LibraryDao {
  _BrokenLibraryDao(super.db);

  @override
  Future<List<MangaDrift>> dueForCheck({
    required DateTime before,
    required DateTime now,
  }) async {
    throw StateError('database closed');
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime.utc(2026, 12, 25, 12);

  late AppDatabase db;
  late LibraryDao libraryDao;
  late _FakeStorage storage;
  late _FakeSources sources;
  late _FakePrefetch prefetch;
  late _MockLogBox logBox;
  late DateTime now;
  LibraryUpdateManager? manager;

  setUp(() {
    db = AppDatabase(executor: MemoryExecutor());
    libraryDao = LibraryDao(db);
    storage = _FakeStorage();
    sources = _FakeSources();
    prefetch = _FakePrefetch();
    logBox = _MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );
    now = start;
  });

  tearDown(() async {
    await manager?.dispose();
    manager = null;
    await db.close();
  });

  Future<void> pump() {
    return Future<void>.delayed(const Duration(milliseconds: 50));
  }

  /// Creates the manager, like an app start, and lets its first check end.
  Future<LibraryUpdateManager> create() async {
    final created = await LibraryUpdateManager.create(
      storage: storage,
      libraryDao: libraryDao,
      listenSourcesUseCase: sources,
      prefetchChapterUseCase: () => prefetch,
      log: logBox,
      clock: () => now,
    );
    manager = created;
    await pump();
    return created;
  }

  Future<void> resume() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pump();
  }

  List<analytics.LogEntryModel> logs() {
    return [
      ...logBox.storage.liveStorage.data.whereType<analytics.LogEntryModel>(),
    ];
  }

  group('setting', () {
    test('empty storage gives the default', () async {
      final manager = await create();

      expect(
        manager.libraryUpdateStream.value,
        const LibraryUpdateSetting(
          isEnabled: false,
          interval: LibraryUpdateInterval.twelveHours,
        ),
      );
    });

    test('stored values are loaded', () async {
      storage.values.addAll({
        'library_auto_update': true,
        'library_update_interval': 'oneDay',
      });

      final manager = await create();

      expect(
        manager.libraryUpdateStream.value,
        const LibraryUpdateSetting(
          isEnabled: true,
          interval: LibraryUpdateInterval.oneDay,
        ),
      );
    });

    test('an unknown stored interval gives the default interval', () async {
      storage.values.addAll({
        'library_auto_update': true,
        'library_update_interval': 'unknown',
      });

      final manager = await create();

      expect(
        manager.libraryUpdateStream.value,
        const LibraryUpdateSetting(isEnabled: true),
      );
    });

    test('a change stores only its own key', () async {
      final manager = await create();

      await manager.updateLibraryUpdate(isEnabled: true);
      expect(storage.values, {'library_auto_update': true});

      storage.values.clear();
      await manager.updateLibraryUpdate(
        interval: LibraryUpdateInterval.threeDays,
      );
      expect(storage.values, {'library_update_interval': 'threeDays'});
    });

    test('two quick changes are both kept', () async {
      final manager = await create();

      final first = manager.updateLibraryUpdate(isEnabled: true);
      final second = manager.updateLibraryUpdate(
        interval: LibraryUpdateInterval.threeDays,
      );
      await Future.wait([first, second]);

      expect(
        manager.libraryUpdateStream.value,
        const LibraryUpdateSetting(
          isEnabled: true,
          interval: LibraryUpdateInterval.threeDays,
        ),
      );
      expect(storage.values, {
        'library_auto_update': true,
        'library_update_interval': 'threeDays',
      });
    });
  });

  group('check', () {
    Future<void> addTitle(
      String id, {
      required Duration checkedAgo,
      String source = 'Asura Scans',
    }) async {
      await MangaDao(db).adds(values: {
        MangaTablesCompanion(
          id: Value(id),
          title: Value(id),
          source: Value(source),
        ): const [],
      });
      await libraryDao.add(id);
      await libraryDao.markChecked(mangaId: id, at: start.subtract(checkedAgo));
    }

    setUp(() async {
      storage.values['library_auto_update'] = true;
      await addTitle('due', checkedAgo: const Duration(hours: 12));
      await addTitle('fresh', checkedAgo: const Duration(hours: 11));
      await addTitle('old', checkedAgo: const Duration(hours: 30));
    });

    int? lastRun() => storage.values['library_update_last_run'] as int?;

    test('an app start queues the due titles, oldest check first', () async {
      await create();

      expect(prefetch.ids, ['old', 'due']);
      expect(lastRun(), start.millisecondsSinceEpoch);
      expect(logs(), isEmpty);
    });

    test('nothing is queued while the switch is off', () async {
      storage.values.remove('library_auto_update');

      await create();
      await resume();

      expect(prefetch.ids, isEmpty);
    });

    test('a check without due titles does not start the pause', () async {
      storage.values['library_update_interval'] = 'threeDays';

      await create();

      expect(prefetch.ids, isEmpty);
      expect(lastRun(), isNull);
    });

    test('a title of a source that is off or deleted is skipped', () async {
      await addTitle(
        'other',
        checkedAgo: const Duration(days: 9),
        source: 'Weeb Central',
      );

      await create();

      expect(prefetch.ids, ['old', 'due']);
      expect(logs(), isEmpty);
    });

    test('a return to the app checks again after an hour', () async {
      await create();
      prefetch.ids.clear();

      now = start.add(const Duration(minutes: 59));
      await resume();
      expect(prefetch.ids, isEmpty);

      now = start.add(const Duration(minutes: 60));
      await resume();
      expect(prefetch.ids, ['old', 'due', 'fresh']);
    });

    test('a restart does not end the pause', () async {
      await create();
      await manager?.dispose();
      prefetch.ids.clear();

      now = start.add(const Duration(minutes: 30));
      await create();

      expect(prefetch.ids, isEmpty);
    });

    test('a last run in the future does not block the check', () async {
      storage.values['library_update_last_run'] = start
          .add(const Duration(days: 300))
          .millisecondsSinceEpoch;

      await create();

      expect(prefetch.ids, ['old', 'due']);
    });

    test('a new interval checks at once', () async {
      final manager = await create();
      prefetch.ids.clear();

      now = start.add(const Duration(minutes: 30));
      await manager.updateLibraryUpdate(
        interval: LibraryUpdateInterval.sixHours,
      );

      expect(prefetch.ids, ['old', 'due', 'fresh']);
    });

    test('turning the switch on checks at once, off stops it', () async {
      storage.values.remove('library_auto_update');
      final manager = await create();

      await manager.updateLibraryUpdate(isEnabled: true);
      expect(prefetch.ids, ['old', 'due']);
      prefetch.ids.clear();

      await manager.updateLibraryUpdate(isEnabled: false);
      now = start.add(const Duration(hours: 2));
      await resume();
      expect(prefetch.ids, isEmpty);
    });

    test('turning the switch off during a check queues nothing', () async {
      final manager = await create();
      prefetch.ids.clear();

      final on = manager.updateLibraryUpdate(
        interval: LibraryUpdateInterval.sixHours,
      );
      final off = manager.updateLibraryUpdate(isEnabled: false);
      await Future.wait([on, off]);
      await pump();

      expect(prefetch.ids, isEmpty);
    });

    test('nothing is queued after dispose', () async {
      final manager = await create();
      prefetch.ids.clear();
      now = start.add(const Duration(hours: 2));

      // The check of this return is still reading the library.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await manager.dispose();
      await pump();
      await resume();

      expect(prefetch.ids, isEmpty);
      expect(logs(), isEmpty);
    });

    test('a failed check is logged and does not stop the start', () async {
      libraryDao = _BrokenLibraryDao(db);

      final manager = await create();

      expect(manager.libraryUpdateStream.value.isEnabled, isTrue);
      expect(logs().single.message, 'Failed to check the library for updates');
      expect(lastRun(), isNull);
    });
  });
}
