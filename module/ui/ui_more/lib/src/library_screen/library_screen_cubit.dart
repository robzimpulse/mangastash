import 'package:domain_manga/domain_manga.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'library_screen_state.dart';

/// Shows and changes the settings of the Library page (#299).
class LibraryScreenCubit extends Cubit<LibraryScreenState>
    with AutoSubscriptionMixin {
  final UpdateLibraryUpdateUseCase _updateLibraryUpdateUseCase;

  LibraryScreenCubit({
    LibraryScreenState initialState = const LibraryScreenState(),
    required ListenLibraryUpdateUseCase listenLibraryUpdateUseCase,
    required this._updateLibraryUpdateUseCase,
  }) : super(
         // Stored setting in the first frame; the stream gives it later.
         initialState.copyWith(
           setting: listenLibraryUpdateUseCase.libraryUpdateStream.value,
         ),
       ) {
    addSubscription(
      listenLibraryUpdateUseCase.libraryUpdateStream.distinct().listen(
        (setting) => emit(state.copyWith(setting: setting)),
      ),
    );
  }

  /// Turns the automatic update on or off.
  void changeAutomaticUpdate(bool value) {
    _updateLibraryUpdateUseCase.updateLibraryUpdate(isEnabled: value);
  }

  /// Chooses the time after which a title is checked again.
  void changeInterval(LibraryUpdateInterval value) {
    _updateLibraryUpdateUseCase.updateLibraryUpdate(interval: value);
  }
}
