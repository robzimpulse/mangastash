// DomainMangaRegistrar: registrations whose lifetime matters.
//
// Run with: fvm flutter test test/domain_manga_registrar_test.dart
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:service_locator/service_locator.dart';

class _MockAppDatabase extends Mock implements AppDatabase {}

class _MockLogBox extends Mock implements analytics.LogBox {}

void main() {
  test('restore is one instance, so it can refuse a second one (#296)',
      () async {
    ServiceLocatorInitiator.setServiceLocatorFactory(
      () => GetItServiceLocator(),
    );
    final logBox = _MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );
    final locator = ServiceLocator.asNewInstance();
    locator.registerSingleton<analytics.LogBox>(logBox);
    locator.registerSingleton<AppDatabase>(_MockAppDatabase());
    await DomainMangaRegistrar().register(locator);

    expect(
      locator<RestoreDatabaseUseCase>(),
      same(locator<RestoreDatabaseUseCase>()),
    );
  });
}
