import 'package:core_analytics/core_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:service_locator/service_locator.dart';

import 'isolate_error_listener.dart';

/// Writes [error] to the log and sends it as one fatal crash report.
///
/// Returns false, and does nothing, while [locator] has no [CrashReporter]:
/// before the first start, and between two starts. [name] is the origin that
/// the log shows, and [message] its text, by default the text of [error].
bool reportFatalError(
  ServiceLocator locator,
  Object error,
  StackTrace? stack, {
  required String name,
  String? message,
}) {
  final reporter = locator.getOrNull<CrashReporter>();
  if (reporter == null) return false;

  locator.getOrNull<LogBox>()?.log(
    message ?? error.toString(),
    name: name,
    error: error,
    stackTrace: stack,
  );
  // Without this mark, the bridge sends the log entry as a second report.
  locator.getOrNull<LogBoxBridge>()?.markFatal(
    error,
    stack ?? StackTrace.empty,
  );
  reporter.reportFatal(error, stack ?? StackTrace.empty);
  return true;
}

/// Sends each uncaught error of the app to [reportFatalError].
///
/// Call it once, before `runApp`. The hooks look up the services at the time of
/// the error, so they also work on the start error screen and after a restart.
/// Until a crash reporter exists, errors are only printed, as Flutter does.
/// Pass no [isolateErrors] on web, which has no isolates. Do not call this in a
/// widget test: the test framework needs its own hooks.
void installErrorHooks(
  ServiceLocator locator, {
  IsolateErrorListener? isolateErrors,
}) {
  FlutterError.onError = (details) {
    final isReported = reportFatalError(
      locator,
      details.exception,
      details.stack,
      name: 'FlutterError',
      message: details.exceptionAsString(),
    );
    if (!isReported) FlutterError.presentError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    return reportFatalError(locator, error, stack, name: 'PlatformDispatcher');
  };

  isolateErrors?.attach((error, stack) {
    final isReported = reportFatalError(
      locator,
      error,
      stack,
      name: 'Isolate',
    );
    if (isReported) return;
    // The engine prints nothing here: this listener has taken the error.
    FlutterError.presentError(
      FlutterErrorDetails(exception: error, stack: stack),
    );
  });
}
