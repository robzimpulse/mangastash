import '../model/date_display.dart';

/// Changes the date setting of the user.
abstract class UpdateDateDisplayUseCase {
  /// Changes and stores the given parts; a part that is null stays as it is.
  Future<void> updateDateDisplay({bool? isRelative, DateDisplayFormat? format});
}
