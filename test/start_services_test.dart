// A start that fails must reach the crash reporter exactly once (#326). Retry
// disposes the services of the failed start, and a database that could not open
// throws its open error there again: that is not a second report.
//
// Run with: fvm flutter test test/start_services_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mangastash/start_services.dart';
import 'package:service_locator/service_locator.dart';

import 'mock/recording_crash_reporter.dart';

/// Registers a database on [executor] and a service that reads from it.
class _DatabaseRegistrar extends Registrar {
  _DatabaseRegistrar(this.executor);

  final QueryExecutor executor;

  @override
  Future<void> register(ServiceLocator locator) async {
    locator.registerLazySingleton(
      () => AppDatabase(executor: MemoryExecutor(executor: executor)),
      dispose: (e) => e.close(),
    );
    locator.registerSingletonAsync<StringBuffer>(() async {
      await locator<AppDatabase>().customSelect('SELECT 1').get();
      return StringBuffer();
    });
  }
}

/// Throws before any service is registered.
class _FailingRegistrar extends Registrar {
  @override
  Future<void> register(ServiceLocator locator) => throw StateError('first');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Each start opens its own database on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late GetItServiceLocator locator;
  late RecordingCrashReporter reporter;

  List<Registrar> registrars(QueryExecutor executor) => [
    CoreAnalyticsRegistrar(
      isSupportedPlatform: () => false,
      fallbackReporter: reporter,
    ),
    _DatabaseRegistrar(executor),
  ];

  /// Starts with a database that cannot open, and expects its error.
  Future<void> failToStart() async {
    await expectLater(
      startServices(
        locator,
        registrars: registrars(
          LazyDatabase(() => throw Exception('cannot open')),
        ),
      ),
      throwsA(predicate((e) => '$e' == 'Exception: cannot open')),
    );
    await pumpEventQueue();
  }

  setUp(() {
    locator = GetItServiceLocator();
    reporter = RecordingCrashReporter();
  });

  test('a failed start is one fatal report, also after Retry', () async {
    await failToStart();
    expect(reporter.fatals, hasLength(1));

    final started = await startServices(
      locator,
      registrars: registrars(MemoryExecutor().build()),
    );
    await pumpEventQueue();

    expect(started, same(locator));
    expect(reporter.fatals, hasLength(1));
    expect(reporter.nonFatals, isEmpty);
    await locator.reset();
  });

  test('two failed starts are two fatal reports', () async {
    await failToStart();
    await failToStart();

    expect(reporter.fatals, hasLength(2));
    expect(reporter.nonFatals, isEmpty);
    await locator.reset(dispose: false);
  });

  test('an error before the crash reporter exists reaches the caller', () async {
    await expectLater(
      startServices(locator, registrars: [_FailingRegistrar()]),
      throwsStateError,
    );
  });
}
