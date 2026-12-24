/// Opens a share or file window of the app itself. A return within 1 minute
/// does not lock the app (#301).
///
/// Usage: `await runOwnWindowUseCase.runOwnWindow(() => SharePlus...)`. Put
/// only the call that opens the window inside: one window covers one leave.
abstract class RunOwnWindowUseCase {
  Future<T> runOwnWindow<T>(Future<T> Function() open);
}
