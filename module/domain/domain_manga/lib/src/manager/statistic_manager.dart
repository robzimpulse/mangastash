// StatisticManager computes the numbers of the Statistic page (issue #298)
// from saved data: the library, the reading history and the chapter counts.
// The library and history streams already hide switched-off sources; the
// chapter counts follow the titles of the library stream.
//
// Usage: registered by DomainMangaRegistrar as ListenStatisticUseCase. It
// keeps no state, so there is nothing to dispose. Tests pass a `clock`.
import 'package:collection/collection.dart';
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:rxdart/rxdart.dart';

import '../model/statistic.dart';
import '../use_case/history/listen_read_history_use_case.dart';
import '../use_case/library/listen_manga_from_library_use_case.dart';
import '../use_case/statistic/listen_statistic_use_case.dart';

/// Live reading and library numbers; see the top of this file for the usage.
class StatisticManager implements ListenStatisticUseCase {
  final LogBox _log;
  final LibraryDao _libraryDao;
  final ListenMangaFromLibraryUseCase _listenMangaFromLibraryUseCase;
  final ListenReadHistoryUseCase _listenReadHistoryUseCase;
  final DateTime Function() _clock;

  /// Days in `Statistic.readsPerDay`.
  static const _days = 30;

  /// Tags in `Statistic.tags`.
  static const _maxTags = 5;

  /// Sources write the same status in different ways.
  static const _statusAliases = {
    'complete': 'completed',
    'canceled': 'cancelled',
  };

  StatisticManager({
    required this._log,
    required this._libraryDao,
    required this._listenMangaFromLibraryUseCase,
    required this._listenReadHistoryUseCase,
    this._clock = DateTime.now,
  });

  @override
  Stream<Statistic> get statisticStream {
    return Rx.combineLatest3(
      _listenMangaFromLibraryUseCase.libraryStateStream,
      _libraryDao.chapterCounts,
      _listenReadHistoryUseCase.readHistoryStream,
      _compute,
    ).doOnError(
      (error, stackTrace) => _log.log(
        'Failed to compute the statistics',
        error: error,
        stackTrace: stackTrace,
        name: runtimeType.toString(),
      ),
    );
  }

  Statistic _compute(
    List<Manga> library,
    List<ChapterCountModel> chapterCounts,
    List<MangaChapter> history,
  ) {
    final now = _clock();
    final titleIds = {...library.map((e) => e.id)};
    final counts = chapterCounts.where((e) => titleIds.contains(e.mangaId));
    final read = counts.map((e) => e.read).sum;

    final readDates = _readDates(history);
    final readsPerDate = <DateTime, int>{};
    for (final date in readDates) {
      readsPerDate.update(_day(date), (e) => e + 1, ifAbsent: () => 1);
    }

    return Statistic(
      today: _day(now),
      chaptersRead: readDates.length,
      readsPerDay: [
        for (var ago = _days - 1; ago >= 0; ago--)
          readsPerDate[_day(now, ago: ago)] ?? 0,
      ],
      streak: _streak(now, readsPerDate.keys.toSet()),
      titles: library.length,
      libraryChaptersRead: read,
      chaptersLeft: counts.map((e) => e.total).sum - read,
      sources: _count(library.map((e) => [e.source]), ignoreCase: false),
      statuses: _count(library.map((e) => [_status(e.status)])),
      tags: _count(
        library.map((e) => [...?e.tags?.map((tag) => tag.name)]),
      ).take(_maxTags).toList(),
    );
  }

  /// Latest reading date of each different chapter, in local time.
  Iterable<DateTime> _readDates(List<MangaChapter> history) {
    final dates = <(String?, String?), DateTime>{};
    for (final MangaChapter(:manga, :chapter) in history) {
      final date = chapter?.lastReadAt?.toLocal();
      if (date == null) continue;
      dates.update(
        (manga?.id, chapter?.chapter ?? chapter?.id),
        (e) => date.isAfter(e) ? date : e,
        ifAbsent: () => date,
      );
    }
    return dates.values;
  }

  /// Midnight of the day [ago] days before [date]. Calendar arithmetic: a day
  /// has 23 or 25 hours when the clocks change.
  DateTime _day(DateTime date, {int ago = 0}) {
    return DateTime(date.year, date.month, date.day - ago);
  }

  int _streak(DateTime now, Set<DateTime> readDays) {
    // Today is not over yet, so a streak up to yesterday still holds.
    final start = readDays.contains(_day(now)) ? 0 : 1;
    var streak = 0;
    while (readDays.contains(_day(now, ago: start + streak))) {
      streak++;
    }
    return streak;
  }

  String _status(String? value) {
    final status = value?.trim().toLowerCase() ?? '';
    if (status.isEmpty) return 'Unknown';
    return toBeginningOfSentenceCase(_statusAliases[status] ?? status);
  }

  /// Counts the titles per name, highest count first, then by name.
  ///
  /// [names] has one list per title; a title counts once per name. Outer spaces
  /// do not matter. With [ignoreCase] letter case does not matter either, and
  /// the first spelling in string order shows.
  List<StatisticCount> _count(
    Iterable<List<String?>> names, {
    bool ignoreCase = true,
  }) {
    final spellings = <String, String>{};
    final counts = <String, int>{};
    for (final title in names) {
      final keys = <String>{};
      for (final name in title.nonNulls.map((e) => e.trim())) {
        if (name.isEmpty) continue;
        final key = ignoreCase ? name.toLowerCase() : name;
        spellings.update(
          key,
          (e) => name.compareTo(e) < 0 ? name : e,
          ifAbsent: () => name,
        );
        if (keys.add(key)) {
          counts.update(key, (e) => e + 1, ifAbsent: () => 1);
        }
      }
    }
    return [
      for (final MapEntry(:key, :value) in counts.entries)
        StatisticCount(spellings[key]!, value),
    ].sorted((a, b) {
      final order = b.count.compareTo(a.count);
      return order != 0 ? order : a.name.compareTo(b.name);
    });
  }
}
