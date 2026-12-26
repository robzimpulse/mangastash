import 'package:core_analytics/core_analytics.dart';

/// A [CrashReporter] that keeps the reported errors and ignores the rest.
///
/// Pass it to `CoreAnalyticsRegistrar` as `fallbackReporter`, with
/// `isSupportedPlatform: () => false`, and read [fatals] and [nonFatals].
class RecordingCrashReporter implements CrashReporter {
  /// The errors of each [reportFatal] call, oldest first.
  final List<Object> fatals = [];

  /// The errors of each [reportNonFatal] call, oldest first.
  final List<Object> nonFatals = [];

  @override
  Future<void> reportFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {
    fatals.add(error);
  }

  @override
  Future<void> reportNonFatal(
    Object error,
    StackTrace stack, {
    String? reason,
  }) async {
    nonFatals.add(error);
  }

  @override
  Future<void> logBreadcrumb(String message) async {}

  @override
  Future<void> setKey(String key, String value) async {}

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}
