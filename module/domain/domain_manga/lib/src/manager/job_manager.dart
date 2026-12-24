// JobManager: drains the persistent prefetch job queue (JobDao) one job at a
// time — manga details, a chapter's images, a manga's full chapter list, or a
// single image — resolving each job's source by name through SourceRegistry
// (issue #115; a job whose source no longer exists fails and is dropped).
//
// Each job runs once: the queue head is followed by id, so a change to the
// head's manga or chapter rows does not start it again (issue #265). JobDao
// puts reader jobs (a chapter, its images) before library jobs; one that comes
// in while another job runs waits for the end of that job (issue #299).
//
// A finished chapter list is recorded as the last check of its library title;
// LibraryUpdateManager reads that time (issue #299).
//
// Usage: resolved from the locator as PrefetchMangaUseCase,
// PrefetchChapterUseCase, ListenPrefetchUseCase, ListenJobUseCase and
// CancelJobUseCase; `dispose()` on teardown.
import 'dart:async';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_network/core_network.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/widgets.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

import '../use_case/cancel_job_use_case.dart';
import '../use_case/chapter/get_all_chapter_use_case.dart';
import '../use_case/chapter/get_chapter_use_case.dart';
import '../use_case/manga/get_manga_use_case.dart';
import '../use_case/parameter/listen_search_parameter_use_case.dart';
import '../use_case/prefetch/listen_job_use_case.dart';
import '../use_case/prefetch/listen_prefetch_use_case.dart';
import '../use_case/prefetch/prefetch_chapter_use_case.dart';
import '../use_case/prefetch/prefetch_manga_use_case.dart';
import 'source_registry.dart';

class JobManager
    with UserAgentMixin, WidgetsBindingObserver
    implements
        PrefetchMangaUseCase,
        PrefetchChapterUseCase,
        ListenPrefetchUseCase,
        CancelJobUseCase,
        ListenJobUseCase {
  final _ongoingJob = BehaviorSubject<JobModel?>.seeded(null);
  final _upcomingJobCount = BehaviorSubject<int>.seeded(0);
  final ValueGetter<GetChapterUseCase> _getChapterUseCase;
  final ValueGetter<GetMangaUseCase> _getMangaUseCase;
  final ValueGetter<GetAllChapterUseCase> _getAllChapterUseCase;
  final ListenSearchParameterUseCase _listenSearchParameterUseCase;
  final SourceRegistry _registry;
  final ImagesCacheManager _manager;
  final JobDao _jobDao;
  final LibraryDao _libraryDao;
  final LogBox _log;

  final Map<String, Future> _ongoingFuture = {};
  final List<StreamSubscription> _subscriptions = [];

  /// The first job of the queue, as far as known.
  JobModel? _next;
  bool _isRunning = false;
  final Set<int> _startedIds = {};

  JobManager({
    required this._log,
    required this._jobDao,
    required this._libraryDao,
    required this._manager,
    required this._listenSearchParameterUseCase,
    required this._registry,
    required this._getChapterUseCase,
    required this._getMangaUseCase,
    required this._getAllChapterUseCase,
  }) {
    _subscriptions.add(
      _jobDao.single
          .distinct((a, b) => a?.id == b?.id)
          .listen(
            (job) {
              _next = job;
              _startNext();
            },
            onError: (Object error, StackTrace stackTrace) {
              _log.log(
                'Failed to read the job queue',
                error: error,
                stackTrace: stackTrace,
                name: runtimeType.toString(),
              );
            },
          ),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  /// Stops the queue: no job starts after this. A job that is already running
  /// finishes on its own.
  Future<void> dispose() async {
    _next = null;
    WidgetsBinding.instance.removeObserver(this);
    await Future.wait(_subscriptions.map((e) => e.cancel()));
    await Future.wait([_ongoingJob.close(), _upcomingJobCount.close()]);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.resumed:
        _log.log('Resume executing jobs', name: runtimeType.toString());
      case AppLifecycleState.inactive:
        _log.log('Pause executing jobs', name: runtimeType.toString());
    }
  }

  /// Starts [_next], unless a job still runs.
  void _startNext() {
    if (_isRunning || _ongoingJob.isClosed) return;
    final job = _next;
    // The row of a finished job can still be first: its removal is not
    // reported yet, or it failed. Ids are never used twice.
    if (job != null && !_startedIds.add(job.id)) return;

    _ongoingJob.add(job);
    if (job == null) return;
    _isRunning = true;
    _onData(job).whenComplete(() {
      _isRunning = false;
      _startNext();
    });
  }

  Future<void> _onData(JobModel job) async {
    try {
      switch (job.type) {
        case JobTypeEnum.prefetchManga:
          await _fetchManga(job);
        case JobTypeEnum.prefetchChapters:
          await _fetchAllChapter(job);
        case JobTypeEnum.prefetchChapter:
          await _fetchChapter(job);
        case JobTypeEnum.prefetchImage:
          await _fetchImage(job);
      }

      _log.log(
        'Success execute job ${job.id} - ${job.type}',
        extra: job.toExtra(),
        name: runtimeType.toString(),
      );
    } catch (error, stackTrace) {
      // LogBoxBridge sends an entry with an error as a crash report. A lost
      // connection is not a fault of the app, and an update fails once per
      // title (issue #299).
      final isConnectionError =
          error is NetworkException ||
          error is PageLoadException ||
          isTransientLoadError(error);
      _log.log(
        'Failed execute job ${job.id} - ${job.type}',
        error: isConnectionError ? null : error,
        stackTrace: isConnectionError ? null : stackTrace,
        extra: {
          ...job.toExtra(),
          if (isConnectionError) 'error': error.toString(),
        },
        name: runtimeType.toString(),
      );
    } finally {
      try {
        await _jobDao.remove(job.id);
      } catch (error, stackTrace) {
        // The database can close while the job still runs.
        _log.log(
          'Failed remove job ${job.id} - ${job.type}',
          error: error,
          stackTrace: stackTrace,
          extra: job.toExtra(),
          name: runtimeType.toString(),
        );
      }
    }
  }

  Future<void> _fetchManga(JobModel job) async {
    final mangaId = job.manga?.id;
    final source = job.manga?.source?.let(_registry.fromName);

    if (mangaId == null || source == null) {
      throw Exception('No Manga ID or Source Url');
    }

    final result = await _getMangaUseCase().execute(
      source: source,
      mangaId: mangaId,
      useCache: false,
    );

    if (result is Error<Manga>) {
      throw result.error;
    }
  }

  Future<void> _fetchChapter(JobModel job) async {
    final mangaId = job.manga?.id;
    final chapterId = job.chapter?.id;
    final source = job.manga?.source?.let(_registry.fromName);

    if (mangaId == null || chapterId == null || source == null) {
      throw Exception('No Manga ID or Chapter ID or Source');
    }

    final result = await _getChapterUseCase().execute(
      source: source,
      mangaId: mangaId,
      chapterId: chapterId,
      useCache: false,
    );

    if (result is Error<Chapter>) {
      throw result.error;
    }

    if (result is Success<Chapter>) {
      for (final image in result.data.images ?? <String>[]) {
        await _jobDao.add(
          JobTablesCompanion.insert(
            mangaId: Value(mangaId),
            chapterId: Value(chapterId),
            imageUrl: Value(image),
            type: JobTypeEnum.prefetchImage,
          ),
        );
      }
    }
  }

  Future<void> _fetchAllChapter(JobModel job) async {
    final mangaId = job.manga?.id;
    final source = job.manga?.source?.let(_registry.fromName);

    if (mangaId == null || source == null) {
      throw Exception('No Manga ID or Source');
    }

    final stream = _listenSearchParameterUseCase.searchParameterState;
    final parameter = stream.valueOrNull?.let(SearchChapterParameter.from);
    await _getAllChapterUseCase().execute(
      source: source,
      mangaId: mangaId,
      parameter: parameter?.copyWith(
        limit: 500,
        offset: 0,
        page: 1,
        orders: {ChapterOrders.chapter: OrderDirections.ascending},
      ),
      useCache: false,
    );
    await _libraryDao.markChecked(mangaId: mangaId, at: DateTime.timestamp());
  }

  Future<void> _fetchImage(JobModel job) async {
    final url = job.image;
    if (url == null) {
      throw Exception('No Image URL');
    }

    await _manager.getSingleFile(url);
  }

  void _ensureExecuted({required Future<void> future}) {
    final id = Uuid().v4();
    _ongoingFuture[id] = future
        .catchError((Object error, StackTrace stackTrace) {
          // The callers do not wait for the row, so nobody else can handle
          // this (issue #299).
          _log.log(
            'Failed to add a job to the queue',
            error: error,
            stackTrace: stackTrace,
            name: runtimeType.toString(),
          );
        })
        .whenComplete(() {
          _ongoingFuture.remove(id);
          _emitUpcomingJobCount();
        });
    _emitUpcomingJobCount();
  }

  void _emitUpcomingJobCount() {
    if (_upcomingJobCount.isClosed) return;
    _upcomingJobCount.add(_ongoingFuture.length);
  }

  @override
  void prefetchChapters({
    required String mangaId,
    required SourceExternal source,
  }) {
    _ensureExecuted(
      future: _jobDao.add(
        JobTablesCompanion.insert(
          type: JobTypeEnum.prefetchChapters,
          // Issue #220: this was Value(mangaId) — the job row recorded the
          // manga id as its source, unlike prefetchChapter/prefetchManga.
          source: Value(source.name),
          mangaId: Value(mangaId),
        ),
      ),
    );
  }

  @override
  void prefetchChapter({
    required String mangaId,
    required String chapterId,
    required SourceExternal source,
  }) {
    _ensureExecuted(
      future: _jobDao.add(
        JobTablesCompanion.insert(
          type: JobTypeEnum.prefetchChapter,
          source: Value(source.name),
          mangaId: Value(mangaId),
          chapterId: Value(chapterId),
        ),
      ),
    );
  }

  @override
  void prefetchManga({
    required String mangaId,
    required SourceExternal source,
  }) {
    _ensureExecuted(
      future: _jobDao.add(
        JobTablesCompanion.insert(
          type: JobTypeEnum.prefetchManga,
          source: Value(source.name),
          mangaId: Value(mangaId),
        ),
      ),
    );
  }

  @override
  void cancelJob({required int id}) {
    if (id == _ongoingJob.valueOrNull?.id) return;
    _jobDao.remove(id);
  }

  @override
  Stream<Set<String>> get chapterIdsStream {
    return _jobDao.streamChapterIds.map(
      (e) => {...e.map((e) => e.chapter?.id).nonNulls},
    );
  }

  @override
  Stream<Set<String>> get mangaIdsStream {
    return _jobDao.streamMangaIds.map(
      (e) => {...e.map((e) => e.manga?.id).nonNulls},
    );
  }

  @override
  Stream<List<JobModel>> get jobs => _jobDao.stream;

  @override
  Stream<int> get jobLength => _jobDao.count;

  @override
  Stream<int> get upcomingJobLength => _upcomingJobCount.stream;

  @override
  Stream<int?> get ongoingJobId => _ongoingJob.stream.map((e) => e?.id);
}
