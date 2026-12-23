import 'package:domain_manga/domain_manga.dart';
import 'package:equatable/equatable.dart';

/// State of the Statistic page: loading until [statistic] or [hasError] is set.
class StatisticScreenState extends Equatable {
  final Statistic? statistic;

  final bool hasError;

  const StatisticScreenState({this.statistic, this.hasError = false});

  @override
  List<Object?> get props => [statistic, hasError];
}
