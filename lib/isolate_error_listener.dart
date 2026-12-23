import 'dart:isolate';

/// Sends the uncaught errors of an isolate to one handler.
///
/// Create one instance and keep it: each [attach] replaces the handler of the
/// call before, so a rebuilt app does not report an error twice. Do not call
/// [attach] on web, which has no isolates.
class IsolateErrorListener {
  /// Listens to [isolate], or to the current isolate when null.
  IsolateErrorListener({this._isolate});

  final Isolate? _isolate;

  RawReceivePort? _port;

  /// Calls [onError] for each uncaught error, in place of any handler before.
  void attach(void Function(Object error, StackTrace stack) onError) {
    detach();
    final port = RawReceivePort((Object? pair) {
      if (pair is! List) return;
      final Object? error = pair.firstOrNull;
      final Object? trace = pair.lastOrNull;
      onError(
        error ?? Exception('Unknown isolate error'),
        trace is String ? StackTrace.fromString(trace) : StackTrace.empty,
      );
    });
    (_isolate ?? Isolate.current).addErrorListener(port.sendPort);
    _port = port;
  }

  /// Removes the handler. Does nothing when there is none.
  void detach() {
    final port = _port;
    if (port == null) return;
    (_isolate ?? Isolate.current).removeErrorListener(port.sendPort);
    port.close();
    _port = null;
  }
}
