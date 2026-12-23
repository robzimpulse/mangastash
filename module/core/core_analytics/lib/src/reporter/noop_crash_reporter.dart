import 'crash_reporter.dart';

/// A [CrashReporter] that does nothing.
///
/// The registrar uses it when no crash service is available.
class NoOpCrashReporter implements CrashReporter {
  const NoOpCrashReporter();

  @override
  Future<void> reportFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {}

  @override
  Future<void> reportNonFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {}

  @override
  Future<void> logBreadcrumb(String message) async {}

  @override
  Future<void> setKey(String key, String value) async {}

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}
