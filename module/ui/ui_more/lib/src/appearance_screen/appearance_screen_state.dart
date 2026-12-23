import 'package:core_environment/core_environment.dart';
import 'package:equatable/equatable.dart';

class AppearanceScreenState extends Equatable {
  final bool isDarkMode;

  /// How dates are shown (#120).
  final DateDisplay dateDisplay;

  const AppearanceScreenState({
    this.isDarkMode = false,
    this.dateDisplay = const DateDisplay(),
  });

  @override
  List<Object?> get props => [isDarkMode, dateDisplay];

  AppearanceScreenState copyWith({
    bool? isDarkMode,
    DateDisplay? dateDisplay,
  }) {
    return AppearanceScreenState(
      isDarkMode: isDarkMode ?? this.isDarkMode,
      dateDisplay: dateDisplay ?? this.dateDisplay,
    );
  }
}
