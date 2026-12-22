import 'package:core_analytics/core_analytics.dart';
import 'package:service_locator/service_locator.dart';

/// Empties [locator] before startup registers its services again.
///
/// A plain `ServiceLocator.reset` rethrows the first error of a dispose
/// function and then keeps every registration, so the next reset fails in the
/// same way. An `AppDatabase` that failed to open does this: closing it throws
/// the open error again, and "Retry" could never succeed (#257).
///
/// Services are disposed in the reverse order of their registration. After an
/// error, those registered before the failing one are dropped without a
/// dispose call. For the database these are only `LogBox` and its bridge, which
/// hold no more than memory.
Future<void> resetLocator(ServiceLocator locator) async {
  try {
    await locator.reset();
  } catch (error, stackTrace) {
    // LogBox is registered first and so disposed last: it still works here,
    // and its bridge still forwards the error to the crash reporter.
    locator.getOrNull<LogBox>()?.log(
      'Failed to dispose the services of the previous startup',
      name: 'Services',
      error: error,
      stackTrace: stackTrace,
    );
    await locator.reset(dispose: false);
  }
}
