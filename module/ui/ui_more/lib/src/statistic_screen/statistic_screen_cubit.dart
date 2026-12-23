import 'package:domain_manga/domain_manga.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'statistic_screen_state.dart';

/// Feeds the Statistic page with the live numbers of [ListenStatisticUseCase].
///
/// Usage: provided by `StatisticScreen.create`; it listens until it is closed.
class StatisticScreenCubit extends Cubit<StatisticScreenState>
    with AutoSubscriptionMixin {
  StatisticScreenCubit({required ListenStatisticUseCase listenStatisticUseCase})
    : super(const StatisticScreenState()) {
    addSubscription(
      listenStatisticUseCase.statisticStream.listen(
        (e) => emit(StatisticScreenState(statistic: e)),
        onError: (_) => emit(const StatisticScreenState(hasError: true)),
      ),
    );
  }
}
