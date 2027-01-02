/// Asks the user to unlock the app, for the lock page (#301).
abstract class UnlockAppUseCase {
  /// Call it when the lock page can be shown. No question opens before that, so
  /// none is above the splash screen or the start error page (#366).
  void start();

  /// For the button of the lock page. Does nothing while the app is not locked
  /// or a question is already open.
  Future<void> unlockApp();
}
