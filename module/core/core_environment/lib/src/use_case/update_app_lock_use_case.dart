/// Turns the app lock on and off (#301).
abstract class UpdateAppLockUseCase {
  /// Whether the device has a passcode, a fingerprint or a face.
  Future<bool> canLock();

  /// Turning on asks first and stays off when the answer is not a success.
  Future<void> updateAppLock({required bool isEnabled});
}
