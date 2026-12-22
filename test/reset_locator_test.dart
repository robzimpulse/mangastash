// A dispose error of the previous startup must not block the next one (#257).
// A database that failed to open throws on close; a healthy one must be closed
// even when another service fails, because a restore replaces its file.
//
// Run with: fvm flutter test test/reset_locator_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mangastash/reset_locator.dart';
import 'package:service_locator/service_locator.dart';

/// A log storage that cannot be written.
class _BrokenStorage extends Storage {
  _BrokenStorage() : super(liveDataStorage: MemoryStorage());

  @override
  void add({required EntryModel log}) => throw StateError('log');
}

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

  test('closes an open database when a later service fails', () async {
    final locator = GetItServiceLocator();

    Future<AppDatabase> start({required bool failOnDispose}) async {
      await resetLocator(locator);
      locator.registerLazySingleton(
        () => AppDatabase(executor: MemoryExecutor()),
        dispose: (e) => e.close(),
      );
      locator.registerSingleton(
        StringBuffer(),
        dispose: (_) => failOnDispose ? throw StateError('later') : null,
      );
      final database = locator<AppDatabase>();
      await database.customSelect('SELECT 1').get();
      return database;
    }

    final first = await start(failOnDispose: true);
    // `AppDatabase.close` would wait for this listener forever.
    first.select(first.mangaTables).watch().listen((_) {}).pause();
    final second = await start(failOnDispose: false);

    expect(second, isNot(same(first)));
    // Drift refuses to use an executor again after it was closed.
    await expectLater(first.customSelect('SELECT 1').get(), throwsStateError);
    await locator.reset();
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('does not create a database only to close it', () async {
    final locator = GetItServiceLocator();
    var created = 0;
    locator.registerLazySingleton(() {
      created++;
      return AppDatabase(executor: MemoryExecutor());
    });
    locator.registerSingleton(
      StringBuffer(),
      dispose: (_) => throw StateError('later'),
    );

    await resetLocator(locator);

    expect(created, 0);
    expect(locator.isRegistered<AppDatabase>(), isFalse);
  });

  test('empties the locator even when logging the error fails', () async {
    final locator = GetItServiceLocator();
    locator.registerSingleton(LogBox(storage: _BrokenStorage()));
    locator.registerSingleton(
      StringBuffer(),
      dispose: (_) => throw StateError('later'),
    );

    await expectLater(resetLocator(locator), throwsStateError);

    expect(locator.isRegistered<LogBox>(), isFalse);
  });
}
