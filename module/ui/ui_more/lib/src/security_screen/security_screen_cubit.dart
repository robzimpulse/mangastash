import 'package:core_environment/core_environment.dart';
import 'package:flutter/widgets.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'security_screen_state.dart';

/// Shows and changes the app lock on the Security page (#301).
class SecurityScreenCubit extends Cubit<SecurityScreenState>
    with AutoSubscriptionMixin {
  final UpdateAppLockUseCase _updateAppLockUseCase;

  /// The user can set a passcode in the phone settings and come back.
  late final AppLifecycleListener _lifecycle;

  SecurityScreenCubit({
    SecurityScreenState initialState = const SecurityScreenState(),
    required ListenAppLockUseCase listenAppLockUseCase,
    required this._updateAppLockUseCase,
  }) : super(
         // Stored setting in the first frame; the stream gives it later.
         initialState.copyWith(
           isEnabled: listenAppLockUseCase.appLockStream.value.isEnabled,
         ),
       ) {
    addSubscription(
      listenAppLockUseCase.appLockStream.listen(
        (appLock) => emit(state.copyWith(isEnabled: appLock.isEnabled)),
      ),
    );
    _lifecycle = AppLifecycleListener(onResume: refresh);
    refresh();
  }

  /// Turns the lock on, after a question of the system, or off.
  void changeAppLock(bool value) {
    _updateAppLockUseCase.updateAppLock(isEnabled: value);
  }

  /// Asks the device again whether it can check the user.
  Future<void> refresh() async {
    final canLock = await _updateAppLockUseCase.canLock();
    emit(state.copyWith(canLock: canLock));
  }

  @override
  Future<void> close() {
    _lifecycle.dispose();
    return super.close();
  }
}
