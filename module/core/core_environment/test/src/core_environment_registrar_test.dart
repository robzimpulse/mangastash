// CoreEnvironmentRegistrar: startup does not read or persist the removed
// 'locale' setting (#330).
//
// Run with: fvm flutter test test/src/core_environment_registrar_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:service_locator/service_locator.dart';

class _MockStorage extends Mock implements SharedPreferencesAsync {}

class _MockLogBox extends Mock implements LogBox {}

class _MockLogStorage extends Mock implements Storage {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startup ignores any stored locale key and registers environment services', () async {
    final storage = _MockStorage();
    final log = _MockLogBox();
    when(() => log.storage).thenReturn(_MockLogStorage());
    when(() => storage.getString(any())).thenAnswer((_) async => null);
    when(() => storage.getBool(any())).thenAnswer((_) async => null);
    when(() => storage.getString('locale')).thenAnswer((_) async => 'zh_Hant_HK');

    final locator = GetItServiceLocator();
    addTearDown(locator.reset);
    locator.registerSingleton<SharedPreferencesAsync>(storage);
    locator.registerSingleton<LogBox>(log);

    await locator.registerRegistrar(CoreEnvironmentRegistrar());
    await locator.allReady();

    verifyNever(() => storage.getString('locale'));
    expect(locator.isRegistered<ListenThemeUseCase>(), isTrue);
    expect(locator.isRegistered<ListenDateDisplayUseCase>(), isTrue);
    expect(locator.isRegistered<ListenAppLockUseCase>(), isTrue);
  });
}
