// StatisticScreen: reading and library numbers from saved data (#298).
//
// Usage: `StatisticScreen.create(locator: locator)` in a route builder.
import 'package:domain_manga/domain_manga.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'statistic_screen_cubit.dart';
import 'statistic_screen_state.dart';
import 'widget/reads_per_day_chart.dart';

/// The page More → Statistic; build it with [create].
class StatisticScreen extends StatelessWidget {
  const StatisticScreen({
    super.key,
  });

  static Widget create({
    required ServiceLocator locator,
  }) {
    return BlocProvider(
      create: (_) => StatisticScreenCubit(listenStatisticUseCase: locator()),
      child: const StatisticScreen(),
    );
  }

  Widget _part(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    return MultiSliver(
      pushPinnedChildren: true,
      children: [
        SliverPinnedHeader(
          child: Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).cardColor,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        SliverList.list(children: children),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required String title,
    required String value,
    String? subtitle,
  }) {
    return ListTile(
      // Not `trailing`: a ListTile limits its height, which cuts large text.
      // The value moves below the title when both do not fit on one line.
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          Text(title),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
      subtitle: subtitle == null ? null : Text(subtitle),
    );
  }

  List<Widget> _counts(
    BuildContext context, {
    required String title,
    required List<StatisticCount> counts,
  }) {
    if (counts.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      ),
      for (final count in counts)
        _row(context, title: count.name, value: '${count.count}'),
    ];
  }

  Widget _reading(BuildContext context, Statistic statistic) {
    final streak = statistic.streak;
    return _part(
      context,
      title: 'Reading',
      children: [
        _row(
          context,
          title: 'Chapters read',
          value: '${statistic.chaptersRead}',
        ),
        _row(context, title: 'Last 7 days', value: '${statistic.last7Days}'),
        _row(context, title: 'Last 30 days', value: '${statistic.last30Days}'),
        _row(
          context,
          title: 'Current streak',
          value: '$streak ${streak == 1 ? 'day' : 'days'}',
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: statistic.chaptersRead == 0
              ? const Text('No chapters read yet')
              : ReadsPerDayChart(statistic: statistic),
        ),
      ],
    );
  }

  Widget _library(BuildContext context, Statistic statistic) {
    return _part(
      context,
      title: 'Library',
      children: [
        if (statistic.titles == 0)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No titles in the library'),
          )
        else ...[
          _row(context, title: 'Titles', value: '${statistic.titles}'),
          _row(
            context,
            title: 'Chapters read',
            value: '${statistic.libraryChaptersRead}',
          ),
          _row(
            context,
            title: 'Chapters left',
            subtitle: 'Of the chapters loaded in the app',
            value: '${statistic.chaptersLeft}',
          ),
          ..._counts(context, title: 'By source', counts: statistic.sources),
          ..._counts(context, title: 'By status', counts: statistic.statuses),
          ..._counts(context, title: 'Top tags', counts: statistic.tags),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(
        title: const Text('Statistic'),
      ),
      body: BlocBuilder<StatisticScreenCubit, StatisticScreenState>(
        builder: (context, state) {
          if (state.hasError) {
            return const Center(child: Text('Could not load the statistics'));
          }
          final statistic = state.statistic;
          if (statistic == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return CustomScrollView(
            slivers: [
              _reading(context, statistic),
              _library(context, statistic),
            ],
          );
        },
      ),
    );
  }
}
