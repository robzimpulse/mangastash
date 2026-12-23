// ReadsPerDayChart: one bar per day for the last 30 days (#298).
//
// Usage: `ReadsPerDayChart(statistic: statistic)` in any width.
import 'dart:math';

import 'package:domain_manga/domain_manga.dart';
import 'package:ui_common/ui_common.dart';

/// Bars of `Statistic.readsPerDay`, with the first day and the most reads.
class ReadsPerDayChart extends StatelessWidget {
  const ReadsPerDayChart({super.key, required this.statistic});

  final Statistic statistic;

  static const double _height = 96;

  /// Height of a day without reads.
  static const double _emptyHeight = 1;

  /// A day with reads always looks higher than an empty one.
  static const double _minHeight = 3;

  Widget _bar(BuildContext context, int reads) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            key: const ValueKey('reads_per_day_bar'),
            constraints: const BoxConstraints(maxWidth: 24),
            height: reads == 0
                ? _emptyHeight
                : max(_minHeight, _height * reads / statistic.busiestDay),
            decoration: BoxDecoration(
              color: reads == 0
                  ? colorScheme.outlineVariant
                  : colorScheme.primary,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateDisplayScope.of(context).format;
    final textStyle = Theme.of(context).textTheme.bodySmall;
    return Semantics(
      container: true,
      label:
          'Chapters read per day in the last 30 days, '
          'most in one day: ${statistic.busiestDay}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _height,
            child: Row(
              children: [
                for (final reads in statistic.readsPerDay) _bar(context, reads),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(dateFormat.format(statistic.firstDay), style: textStyle),
              Text('most: ${statistic.busiestDay}', style: textStyle),
              Text('Today', style: textStyle),
            ],
          ),
        ],
      ),
    );
  }
}
