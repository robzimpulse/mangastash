import 'package:rxdart/streams.dart';

import '../model/date_display.dart';

/// The date setting of the user, now and after each change.
abstract class ListenDateDisplayUseCase {
  ValueStream<DateDisplay> get dateDisplayStream;
}
