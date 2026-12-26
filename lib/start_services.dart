import 'package:service_locator/service_locator.dart';

import 'error_reporting.dart';
import 'reset_locator.dart';

/// Starts the services of [registrars], in this order, and returns [locator]
/// when all are ready.
///
/// Call it for the first start and for each restart: it disposes the services
/// of the previous start first. An error of a registrar is sent as one fatal
/// crash report and then thrown again, so that the caller can show it (#326).
Future<ServiceLocator> startServices(
  ServiceLocator locator, {
  required List<Registrar> registrars,
}) async {
  await resetLocator(locator);
  try {
    for (final registrar in registrars) {
      await locator.registerRegistrar(registrar);
    }
    await locator.allReady();
    return locator;
  } catch (error, stackTrace) {
    reportFatalError(locator, error, stackTrace, name: 'Startup');
    rethrow;
  }
}
