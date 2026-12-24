// LibraryUpdateManager: looks for new chapters of the library titles when the
// app opens (#299). It keeps the setting of the user in the shared preferences
// and queues one chapter list job for each title whose last check is older than
// the chosen interval. JobManager runs the jobs and records the check.
//
// Usage: `await LibraryUpdateManager.create(...)` starts the first check; use it
// through ListenLibraryUpdateUseCase and UpdateLibraryUpdateUseCase, and call
// [LibraryUpdateManager.dispose] when its owner is torn down.
import 'package:collection/collection.dart';
import 'package:core_analytics/core_analytics.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:rxdart/rxdart.dart';

import '../model/library_update_setting.dart';
import '../use_case/library/listen_library_update_use_case.dart';
import '../use_case/library/update_library_update_use_case.dart';
import '../use_case/prefetch/prefetch_chapter_use_case.dart';
import '../use_case/source/listen_sources_use_case.dart';

class LibraryUpdateManager
    with WidgetsBindingObserver
    implements ListenLibraryUpdateUseCase, UpdateLibraryUpdateUseCase {
  final SharedPreferencesAsync _storage;
  final LibraryDao _libraryDao;
  final ListenSourcesUseCase _listenSourcesUseCase;
  final ValueGetter<PrefetchChapterUseCase> _prefetchChapterUseCase;
  final LogBox _log;
  final DateTime Function() _clock;

  final BehaviorSubject<LibraryUpdateSetting> _setting;

  /// When titles were last queued.
  DateTime? _lastRun;

  /// Titles that fail stay due. This pause keeps the app from asking for them
  /// again each time the user returns to it.
  static const _pause = Duration(hours: 1);

  static const _isEnabledKey = 'library_auto_update';
  static const _intervalKey = 'library_update_interval';
  static const _lastRunKey = 'library_update_last_run';

  LibraryUpdateManager._({
    required this._storage,
    required this._libraryDao,
    required this._listenSourcesUseCase,
    required this._prefetchChapterUseCase,
    required this._log,
    required this._clock,
    required LibraryUpdateSetting initialSetting,
    required this._lastRun,
  }) : _setting = BehaviorSubject.seeded(initialSetting) {
    WidgetsBinding.instance.addObserver(this);
    _check(isAutomatic: true);
  }

  /// Loads the setting and starts the first check without waiting for it. A
  /// missing or unknown stored value gives the default.
  static Future<LibraryUpdateManager> create({
    required SharedPreferencesAsync storage,
    required LibraryDao libraryDao,
    required ListenSourcesUseCase listenSourcesUseCase,
    required ValueGetter<PrefetchChapterUseCase> prefetchChapterUseCase,
    required LogBox log,
    DateTime Function() clock = DateTime.timestamp,
  }) async {
    final isEnabled = await storage.getBool(_isEnabledKey);
    final interval = await storage.getString(_intervalKey);
    final lastRun = await storage.getInt(_lastRunKey);
    return LibraryUpdateManager._(
      storage: storage,
      libraryDao: libraryDao,
      listenSourcesUseCase: listenSourcesUseCase,
      prefetchChapterUseCase: prefetchChapterUseCase,
      log: log,
      clock: clock,
      initialSetting: const LibraryUpdateSetting().copyWith(
        isEnabled: isEnabled,
        interval: LibraryUpdateInterval.values.firstWhereOrNull(
          (e) => e.name == interval,
        ),
      ),
      lastRun: lastRun == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastRun, isUtc: true),
    );
  }

  /// Stops the checks. A check that still reads the library queues nothing.
  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    await _setting.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) _check(isAutomatic: true);
  }

  @override
  ValueStream<LibraryUpdateSetting> get libraryUpdateStream => _setting.stream;

  @override
  Future<void> updateLibraryUpdate({
    bool? isEnabled,
    LibraryUpdateInterval? interval,
  }) async {
    // Publish before the writes, so that a second quick change starts from
    // this one.
    _setting.add(
      _setting.value.copyWith(isEnabled: isEnabled, interval: interval),
    );
    if (isEnabled != null) await _storage.setBool(_isEnabledKey, isEnabled);
    if (interval != null) await _storage.setString(_intervalKey, interval.name);
    await _check(isAutomatic: false);
  }

  bool get _isOff => _setting.isClosed || !_setting.value.isEnabled;

  /// Queues the titles that are due. An automatic check does nothing within
  /// [_pause] after the last one that queued titles.
  Future<void> _check({required bool isAutomatic}) async {
    if (_isOff) return;
    final now = _clock();
    final lastRun = _lastRun;
    // abs(): a last run in the future comes from a wrong device clock.
    final isPaused =
        lastRun != null && now.difference(lastRun).abs() < _pause;
    if (isAutomatic && isPaused) return;

    try {
      final titles = await _libraryDao.dueForCheck(
        before: now.subtract(_setting.value.interval.duration),
        now: now,
      );
      if (_isOff) return;

      final sources = {
        for (final source in _listenSourcesUseCase.sourceStateStream.value)
          source.name: source,
      };
      var isQueued = false;
      for (final title in titles) {
        final source = sources[title.source];
        if (source == null) continue;
        _prefetchChapterUseCase().prefetchChapters(
          mangaId: title.id,
          source: source,
        );
        isQueued = true;
      }
      if (!isQueued) return;

      _lastRun = now;
      await _storage.setInt(_lastRunKey, now.millisecondsSinceEpoch);
    } catch (error, stackTrace) {
      _log.log(
        'Failed to check the library for updates',
        error: error,
        stackTrace: stackTrace,
        name: runtimeType.toString(),
      );
    }
  }
}
