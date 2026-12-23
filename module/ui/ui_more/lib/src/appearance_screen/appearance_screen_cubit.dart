import 'package:core_environment/core_environment.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';

import 'appearance_screen_state.dart';

class AppearanceScreenCubit extends Cubit<AppearanceScreenState>
    with AutoSubscriptionMixin {
  final UpdateThemeUseCase _updateThemeUseCase;
  final UpdateDateDisplayUseCase _updateDateDisplayUseCase;

  AppearanceScreenCubit({
    AppearanceScreenState initialState = const AppearanceScreenState(),
    required this._updateThemeUseCase,
    required ListenThemeUseCase listenThemeUseCase,
    required this._updateDateDisplayUseCase,
    required ListenDateDisplayUseCase listenDateDisplayUseCase,
  })  : super(
          // Stored setting in the first frame; the stream gives it later.
          initialState.copyWith(
            dateDisplay: listenDateDisplayUseCase.dateDisplayStream.value,
          ),
        ) {
    addSubscription(
      listenThemeUseCase.themeDataStream.distinct().listen(_updateThemeData),
    );
    addSubscription(
      listenDateDisplayUseCase.dateDisplayStream.distinct().listen(
        _updateDateDisplay,
      ),
    );
  }

  void _updateThemeData(ThemeData data) {
    emit(state.copyWith(isDarkMode: data.brightness == Brightness.dark));
  }

  void _updateDateDisplay(DateDisplay dateDisplay) {
    emit(state.copyWith(dateDisplay: dateDisplay));
  }

  /// Shows dates as relative ones, or in the chosen format.
  void changeRelativeTimestamps(bool value) {
    _updateDateDisplayUseCase.updateDateDisplay(isRelative: value);
  }

  /// Chooses the format of dates that are not relative.
  void changeDateFormat(DateDisplayFormat value) {
    _updateDateDisplayUseCase.updateDateDisplay(format: value);
  }

  void changeDarkMode(bool value) {
    _updateThemeUseCase.updateTheme(
      theme: value ? ThemeData.dark() : ThemeData.light(),
    );
  }
}
