import '../../model/statistic.dart';

/// Streams the numbers of the Statistic page (issue #298).
///
/// The stream gives the current numbers first, then new ones on every change
/// of the library, the chapters, the reading history or the enabled sources.
/// Usage: `locator<ListenStatisticUseCase>().statisticStream.listen(...)`.
abstract class ListenStatisticUseCase {
  Stream<Statistic> get statisticStream;
}
