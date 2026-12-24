// LibraryUpdateSetting: whether and how often the app looks for new chapters
// of the library titles (#299). Read it through ListenLibraryUpdateUseCase.
import 'package:equatable/equatable.dart';

/// The time after which a library title is checked again. The name of a value
/// is stored, so do not rename one.
enum LibraryUpdateInterval {
  sixHours(Duration(hours: 6), '6 hours'),
  twelveHours(Duration(hours: 12), '12 hours'),
  oneDay(Duration(days: 1), '1 day'),
  threeDays(Duration(days: 3), '3 days');

  const LibraryUpdateInterval(this.duration, this.label);

  final Duration duration;

  /// The text that the user sees.
  final String label;
}

/// The automatic update of the library: off by default.
class LibraryUpdateSetting extends Equatable {
  final bool isEnabled;
  final LibraryUpdateInterval interval;

  const LibraryUpdateSetting({
    this.isEnabled = false,
    this.interval = LibraryUpdateInterval.twelveHours,
  });

  @override
  List<Object?> get props => [isEnabled, interval];

  /// This setting with the given values changed.
  LibraryUpdateSetting copyWith({
    bool? isEnabled,
    LibraryUpdateInterval? interval,
  }) {
    return LibraryUpdateSetting(
      isEnabled: isEnabled ?? this.isEnabled,
      interval: interval ?? this.interval,
    );
  }
}
