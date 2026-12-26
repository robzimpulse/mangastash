// The global error hooks look up the log and the crash reporter at the time of
// the error (#326): they are set once, before the first start of the services,
// and must also work between two starts and after a restart.
//
// Run with: fvm flutter test test/error_reporting_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/error_reporting.dart';
import 'package:mangastash/isolate_error_listener.dart';
import 'package:mangastash/reset_locator.dart';
import 'package:service_locator/service_locator.dart';

import 'mock/recording_crash_reporter.dart';

/// Keeps the handler, so that a test can call it. An error in the test isolate
/// itself would stop the test run.
class _FakeIsolateErrorListener extends IsolateErrorListener {
  late void Function(Object error, StackTrace stack) onError;

  @override
  void attach(void Function(Object error, StackTrace stack) onError) {
    this.onError = onError;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GetItServiceLocator locator;

  /// Registers the analytics services with [reporter] as crash reporter.
  Future<void> register(RecordingCrashReporter reporter) {
    return locator.registerRegistrar(
      CoreAnalyticsRegistrar(
        isSupportedPlatform: () => false,
        fallbackReporter: reporter,
      ),
    );
  }

  setUp(() {
    locator = GetItServiceLocator();
    final onFlutterError = FlutterError.onError;
    final presentError = FlutterError.presentError;
    final onPlatformError = PlatformDispatcher.instance.onError;
    addTearDown(() async {
      FlutterError.onError = onFlutterError;
      FlutterError.presentError = presentError;
      PlatformDispatcher.instance.onError = onPlatformError;
      await locator.reset();
    });
  });

  test('an error before the crash reporter exists keeps the default '
      'behaviour', () {
    final presented = <Object>[];
    FlutterError.presentError = (details) => presented.add(details.exception);

    installErrorHooks(locator);
    FlutterError.onError!(const FlutterErrorDetails(exception: 'a'));

    expect(presented, ['a']);
    expect(PlatformDispatcher.instance.onError!('b', StackTrace.empty), isFalse);
  });

  // An error thrown directly in a timer reaches only the isolate listener.
  test('an isolate error is printed, or reported once there is a crash '
      'reporter', () async {
    final isolateErrors = _FakeIsolateErrorListener();
    final reporter = RecordingCrashReporter();
    final presented = <Object>[];
    FlutterError.presentError = (details) => presented.add(details.exception);

    installErrorHooks(locator, isolateErrors: isolateErrors);
    isolateErrors.onError('a', StackTrace.empty);
    expect(presented, ['a']);

    await register(reporter);
    isolateErrors.onError('b', StackTrace.empty);
    await pumpEventQueue();

    expect(presented, ['a']);
    expect(reporter.fatals, ['b']);
    expect(reporter.nonFatals, isEmpty);
  });

  test('each error is one fatal report and one log entry', () async {
    final reporter = RecordingCrashReporter();
    final presented = <Object>[];
    FlutterError.presentError = (details) => presented.add(details.exception);
    await register(reporter);

    installErrorHooks(locator);
    FlutterError.onError!(const FlutterErrorDetails(exception: 'a'));
    final handled = PlatformDispatcher.instance.onError!('b', StackTrace.empty);
    await pumpEventQueue();

    expect(handled, isTrue);
    expect(presented, isEmpty);
    expect(reporter.fatals, ['a', 'b']);
    expect(reporter.nonFatals, isEmpty);
    final logged =
        locator<LogBox>().storage.liveStorage.data
            .whereType<LogEntryModel>()
            .where((e) => e.error != null)
            .toList();
    expect(logged.map((e) => e.error), unorderedEquals(['a', 'b']));
    expect(
      logged.map((e) => e.name),
      unorderedEquals(['FlutterError', 'PlatformDispatcher']),
    );
  });

  test('the hooks use the services of the latest start', () async {
    final first = RecordingCrashReporter();
    final second = RecordingCrashReporter();

    installErrorHooks(locator);
    await register(first);
    await resetLocator(locator);
    await register(second);
    PlatformDispatcher.instance.onError!('a', StackTrace.empty);

    expect(first.fatals, isEmpty);
    expect(second.fatals, ['a']);
  });
}
