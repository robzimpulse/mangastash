// DateDisplayManager: loads, publishes and stores the date setting (#120).
//
// Run with: fvm flutter test test/src/manager/date_display_manager_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:core_environment/src/manager/date_display_manager.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockStorage extends Mock implements SharedPreferencesAsync {}

void main() {
  late _MockStorage storage;

  Future<DateDisplayManager> create({bool? isRelative, String? format}) {
    when(
      () => storage.getBool('is_relative_timestamp'),
    ).thenAnswer((_) async => isRelative);
    when(
      () => storage.getString('date_format'),
    ).thenAnswer((_) async => format);
    return DateDisplayManager.create(storage: storage);
  }

  setUp(() {
    storage = _MockStorage();
    when(() => storage.setBool(any(), any())).thenAnswer((_) async {});
    when(() => storage.setString(any(), any())).thenAnswer((_) async {});
  });

  test('empty storage gives the default', () async {
    final manager = await create();

    expect(manager.dateDisplayStream.value, const DateDisplay());
  });

  test('stored values are loaded', () async {
    final manager = await create(isRelative: false, format: 'yearMonthDay');

    expect(
      manager.dateDisplayStream.value,
      const DateDisplay(
        isRelative: false,
        format: DateDisplayFormat.yearMonthDay,
      ),
    );
  });

  test('an unknown stored format gives the default format', () async {
    final manager = await create(isRelative: false, format: 'unknown');

    expect(
      manager.dateDisplayStream.value,
      const DateDisplay(isRelative: false),
    );
  });

  test('a change stores only its own key', () async {
    final manager = await create();

    await manager.updateDateDisplay(isRelative: false);
    verify(() => storage.setBool('is_relative_timestamp', false)).called(1);
    verifyNever(() => storage.setString(any(), any()));

    await manager.updateDateDisplay(format: DateDisplayFormat.monthDayYear);
    verify(() => storage.setString('date_format', 'monthDayYear')).called(1);
    verifyNever(() => storage.setBool(any(), any()));
  });

  test('two quick changes are both kept', () async {
    final manager = await create();

    await Future.wait([
      manager.updateDateDisplay(isRelative: false),
      manager.updateDateDisplay(format: DateDisplayFormat.dayMonthYear),
    ]);

    expect(
      manager.dateDisplayStream.value,
      const DateDisplay(
        isRelative: false,
        format: DateDisplayFormat.dayMonthYear,
      ),
    );
  });
}
