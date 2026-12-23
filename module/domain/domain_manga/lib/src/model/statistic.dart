// Statistic: the numbers of the Statistic page (issue #298).
//
// Usage: listen to `ListenStatisticUseCase.statisticStream`.
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

/// Number of library titles that share [name] (a source, status or tag).
class StatisticCount extends Equatable {
  const StatisticCount(this.name, this.count);

  final String name;
  final int count;

  @override
  List<Object?> get props => [name, count];
}

/// Reading numbers of all titles and library numbers of library titles.
class Statistic extends Equatable {
  const Statistic({
    required this.today,
    required this.chaptersRead,
    required this.readsPerDay,
    required this.streak,
    required this.titles,
    required this.libraryChaptersRead,
    required this.chaptersLeft,
    required this.sources,
    required this.statuses,
    required this.tags,
  });

  /// Midnight of the current day, in the time zone of the device.
  final DateTime today;

  /// Different chapters that were ever read, in the library or not.
  final int chaptersRead;

  /// Chapters read on each of the last 30 days: oldest first, [today] last.
  final List<int> readsPerDay;

  /// Days in a row with a chapter read, up to today or yesterday.
  final int streak;

  /// Titles in the library.
  final int titles;

  /// Different chapters read of the library titles.
  final int libraryChaptersRead;

  /// Different unread chapters of the library titles.
  final int chaptersLeft;

  /// Library titles per source, highest count first.
  final List<StatisticCount> sources;

  /// Library titles per status, highest count first.
  final List<StatisticCount> statuses;

  /// The five tags that most library titles have, highest count first.
  final List<StatisticCount> tags;

  int get last7Days => readsPerDay.skip(readsPerDay.length - 7).sum;

  int get last30Days => readsPerDay.sum;

  /// Highest number of chapters read in one of the 30 days.
  int get busiestDay => readsPerDay.max;

  /// Day of the first value of [readsPerDay].
  DateTime get firstDay {
    return DateTime(
      today.year,
      today.month,
      today.day - readsPerDay.length + 1,
    );
  }

  @override
  List<Object?> get props => [
    today,
    chaptersRead,
    readsPerDay,
    streak,
    titles,
    libraryChaptersRead,
    chaptersLeft,
    sources,
    statuses,
    tags,
  ];
}
