// A startup that failed to open the database must not block the next one:
// closing that database throws the open error again (#257).
//
// Run with: fvm flutter test test/reset_locator_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mangastash/reset_locator.dart';
import 'package:service_locator/service_locator.dart';

void main() {
  // The second startup opens a second database on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('startup succeeds after one that could not open the database', () async {
    final locator = GetItServiceLocator();
    final logBox = LogBox(
      storage: Storage(liveDataStorage: MemoryStorage()),
    );

    Future<void> start(QueryExecutor executor) async {
      await resetLocator(locator);
      locator.registerSingleton(logBox);
      locator.registerLazySingleton(
        () => AppDatabase(executor: MemoryExecutor(executor: executor)),
        dispose: (e) => e.close(),
      );
      await locator<AppDatabase>().customSelect('SELECT 1').get();
    }

    await expectLater(
      start(LazyDatabase(() => throw Exception('cannot open'))),
      throwsA(isA<Exception>()),
    );

    await start(MemoryExecutor().build());

    expect(
      logBox.storage.liveStorage.data.whereType<LogEntryModel>().single.error,
      contains('cannot open'),
    );
    await locator.reset();
  });
}
