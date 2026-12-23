import 'package:core_analytics/core_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NoOpCrashReporter', () {
    test('every call completes', () async {
      const reporter = NoOpCrashReporter();
      await expectLater(
        Future.wait([
          reporter.reportFatal(Exception('boom'), StackTrace.empty),
          reporter.reportNonFatal(Exception('oops'), StackTrace.empty),
          reporter.logBreadcrumb('nav'),
          reporter.setKey('source', 'mangadex'),
          reporter.setCollectionEnabled(false),
        ]),
        completes,
      );
    });
  });
}
