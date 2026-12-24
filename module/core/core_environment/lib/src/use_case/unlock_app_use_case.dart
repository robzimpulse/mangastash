/// Asks the user to unlock the app, for the button of the lock page (#301).
/// Does nothing while the app is not locked or a question is already open.
abstract class UnlockAppUseCase {
  Future<void> unlockApp();
}
