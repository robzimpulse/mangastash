// DomainMangaRegistrar: registrations whose lifetime matters.
//
// Run with: fvm flutter test test/domain_manga_registrar_test.dart
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_network/core_network.dart' hide Storage;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:service_locator/service_locator.dart';

class _MockRunSourceScriptUseCase extends Mock
    implements RunSourceScriptUseCase {}

class _MockAppDatabase extends Mock implements AppDatabase {}

class _FakeSharedPreferencesAsync extends Fake
    implements SharedPreferencesAsync {}

class _MockLogBox extends Mock implements analytics.LogBox {}

void main() {
  test('the network knows the source of a host (#332)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    ServiceLocatorInitiator.setServiceLocatorFactory(
      () => GetItServiceLocator(),
    );
    final logBox = _MockLogBox();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: analytics.MemoryStorage()),
    );
    final db = AppDatabase(executor: MemoryExecutor());
    addTearDown(db.close);
    final queue = RequestQueue();
    final referer = RefererInterceptor();
    final locator = ServiceLocator.asNewInstance();
    locator.registerSingleton<analytics.LogBox>(logBox);
    locator.registerSingleton<AppDatabase>(db);
    locator.registerSingleton<SourceScriptDao>(SourceScriptDao(db));
    locator.registerSingleton<RunSourceScriptUseCase>(
      _MockRunSourceScriptUseCase(),
    );
    locator.registerSingleton<RequestQueue>(queue);
    locator.registerSingleton<RefererInterceptor>(referer);
    await DomainMangaRegistrar().register(locator);

    final registry = await locator.getAsync<SourceRegistry>();
    addTearDown(registry.close);
    await registry.save(
      '// ==MangaStashSource==\n'
      '// {"id": "two", "name": "Two", "baseUrl": "https://one.com", '
      '"version": 1, "contract": 1, "hosts": ["one.com", "cdn.two.com"]}\n'
      '// ==/MangaStashSource==\n',
    );

    expect(queue.sourceOf!('img.two.com'), 'Two');
    expect(referer.refererOf!('img.two.com'), 'https://one.com/');
  });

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
    locator.registerSingleton<SharedPreferencesAsync>(
      _FakeSharedPreferencesAsync(),
    );
    await DomainMangaRegistrar().register(locator);

    expect(
      locator<RestoreDatabaseUseCase>(),
      same(locator<RestoreDatabaseUseCase>()),
    );
  });
}
