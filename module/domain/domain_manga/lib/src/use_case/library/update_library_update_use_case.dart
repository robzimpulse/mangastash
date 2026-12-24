import '../../model/library_update_setting.dart';

/// Changes the setting of the automatic library update (#299).
abstract class UpdateLibraryUpdateUseCase {
  /// Stores the given values. When the update is on, titles that are due are
  /// checked at once.
  Future<void> updateLibraryUpdate({
    bool? isEnabled,
    LibraryUpdateInterval? interval,
  });
}
