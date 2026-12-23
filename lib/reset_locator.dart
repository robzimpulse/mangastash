import 'package:core_analytics/core_analytics.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:service_locator/service_locator.dart';

/// Empties [locator] before startup registers its services again.
///
/// A plain `ServiceLocator.reset` rethrows the first error of a dispose
/// function and then keeps every registration, so the next reset fails in the
/// same way. An `AppDatabase` that failed to open does this: closing it throws
/// the open error again, and "Retry" could never succeed (#257).
///
/// Services are disposed in the reverse order of their registration. After an
/// error, an open `AppDatabase` is still closed, because a restore replaces its
/// file at the next open. The other services registered before the failing one
/// are dropped without a dispose call.
Future<void> resetLocator(ServiceLocator locator) async {
  try {
    await locator.reset();
  } catch (error, stackTrace) {
    try {
      await _closeDatabase(locator);
      // LogBox is registered first and so disposed last: it still works here,
      // and its bridge still forwards the error to the crash reporter.
      locator.getOrNull<LogBox>()?.log(
        'Failed to dispose the services of the previous startup',
        name: 'Services',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      await locator.reset(dispose: false);
    }
  }
}

/// Closes the `AppDatabase` of [locator], if one was created. Never throws.
Future<void> _closeDatabase(ServiceLocator locator) async {
  if (!locator.isRegistered<AppDatabase>()) return;
  try {
    // Calls the function only for an existing instance, so this does not
    // create a database. Closing a closed one does nothing. Only the executor
    // is closed: `AppDatabase.close` first waits for every stream listener, and
    // a paused one, left by the service that failed, would block it forever.
    await locator.resetLazySingleton<AppDatabase>(
      disposingFunction: (database) => database.executor.close(),
    );
  } catch (_) {
    // A database that failed to open throws the open error again.
  }
}
