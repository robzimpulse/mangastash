import 'package:rxdart/rxdart.dart';

import '../../model/library_update_setting.dart';

/// Gives the setting of the automatic library update (#299).
abstract class ListenLibraryUpdateUseCase {
  /// The current setting and each later change.
  ValueStream<LibraryUpdateSetting> get libraryUpdateStream;
}
