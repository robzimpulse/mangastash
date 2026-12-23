import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class FakeLogBox extends Mock implements LogBox {}

class FakeStorage extends Mock implements Storage {}

class FakeEntryModel extends Fake implements EntryModel {}

void main() {
  group('ParseableDateStringExtension', () {
    late FakeLogBox fakeLogBox;
    late FakeStorage mockStorage;

    setUp(() {
      fakeLogBox = FakeLogBox();
      mockStorage = FakeStorage();

      registerFallbackValue(FakeEntryModel());

      when(() => fakeLogBox.storage).thenReturn(mockStorage);
      when(() => fakeLogBox.routes).thenReturn({});
      // Add empty action to prevent UnimplementedError
      when(() => mockStorage.add(log: any(named: 'log'))).thenAnswer((_) {});
    });

    test('asDateTime handles empty string', () async {
      final date = await ''.asDateTime(logbox: fakeLogBox);
      expect(date, isNull);

      final captured = verify(
        () => mockStorage.add(log: captureAny(named: 'log')),
      ).captured;
      expect(captured.last, isA<LogEntryModel>());
      expect((captured.last as LogEntryModel).message, contains('Failed Parsing Date'));
    });

    test('asDateTime parses ISO 8601 strings', () async {
      const isoString = '2023-10-25T14:30:00.000Z';
      final date = await isoString.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);
      expect(date!.year, equals(2023));
      expect(date.month, equals(10));
      expect(date.day, equals(25));
    });

    test('asDateTime parses exact custom formats', () async {
      const customString = 'October 25 2023';
      final date = await customString.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);
      final localDate = date!.toLocal();
      expect(localDate.year, equals(2023));
      expect(localDate.month, equals(10));
      expect(localDate.day, equals(25));
    });

    test('asDateTime parses slash format', () async {
      const customString = '10/25/2023';
      final date = await customString.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);
      final localDate = date!.toLocal();
      expect(localDate.year, equals(2023));
      expect(localDate.month, equals(10));
      expect(localDate.day, equals(25));
    });

    test('asDateTime parses full month name with comma', () async {
      for (final (input, month, day) in [
        ('August 7, 2026', 8, 7),
        ('April 18, 2026', 4, 18),
        ('August 07, 2026', 8, 7),
      ]) {
        final date = await input.asDateTime(logbox: fakeLogBox);
        expect(date, isNotNull, reason: input);
        expect(date!.isUtc, isTrue, reason: input);
        final local = date.toLocal();
        expect(
          [local.year, local.month, local.day],
          [2026, month, day],
          reason: input,
        );
      }
    });

    test('asDateTime parses abbreviated month name with comma', () async {
      final date = await 'Aug 7, 2026'.asDateTime(logbox: fakeLogBox);
      expect(date, isNotNull);
      final local = date!.toLocal();
      expect([local.year, local.month, local.day], [2026, 8, 7]);
    });

    test(
      'asDateTime rejects an impossible comma date and logs it',
      () async {
        final date = await 'August 32, 2026'.asDateTime(logbox: fakeLogBox);
        expect(date, isNull);
        final captured =
            verify(
              () => mockStorage.add(log: captureAny(named: 'log')),
            ).captured;
        expect(captured, hasLength(1));
        expect(
          (captured.single as LogEntryModel).message,
          contains('August 32, 2026'),
        );
      },
    );

    test('asDateTime parses relative dates - yesterday', () async {
      final date = await 'yesterday'.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);

      final expected = DateTime.now().subtract(const Duration(days: 1));
      expect(date!.day, equals(expected.day));
      expect(date.month, equals(expected.month));
      expect(date.year, equals(expected.year));
    });

    test('asDateTime parses relative dates - today', () async {
      final date = await 'today'.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);

      final expected = DateTime.now();
      expect(date!.day, equals(expected.day));
    });

    test('asDateTime parses relative dates with ago syntax', () async {
      final now = DateTime.now();

      final secDate = await '5 sec ago'.asDateTime(logbox: fakeLogBox);
      expect(secDate, isNotNull);
      // Give 1 second tolerance for test execution time
      expect(now.difference(secDate!).inSeconds, inInclusiveRange(4, 6));

      final minDate = await '10 min ago'.asDateTime(logbox: fakeLogBox);
      expect(minDate, isNotNull);
      expect(now.difference(minDate!).inMinutes, inInclusiveRange(9, 11));

      final hourDate = await '3 hour ago'.asDateTime(logbox: fakeLogBox);
      expect(hourDate, isNotNull);
      expect(now.difference(hourDate!).inMinutes, inInclusiveRange(179, 181));

      final dayDate = await '2 day ago'.asDateTime(logbox: fakeLogBox);
      expect(dayDate, isNotNull);
      expect(now.difference(dayDate!).inHours, inInclusiveRange(47, 49));

      final weekDate = await '4 week ago'.asDateTime(logbox: fakeLogBox);
      expect(weekDate, isNotNull);
      expect(now.difference(weekDate!).inDays, inInclusiveRange(27, 29));

      final monthDate = await '2 month ago'.asDateTime(logbox: fakeLogBox);
      expect(monthDate, isNotNull);

      final yearDate = await '1 year ago'.asDateTime(logbox: fakeLogBox);
      expect(yearDate, isNotNull);
      expect(yearDate!.year, equals(now.year - 1));
    });

    test('asDateTime parses relative dates without a number (#267)', () async {
      for (final (input, age) in [
        ('Just now', Duration.zero),
        ('a day ago', const Duration(days: 1)),
        ('an hour ago', const Duration(hours: 1)),
        ('last week', const Duration(days: 7)),
      ]) {
        final date = await input.asDateTime(logbox: fakeLogBox);

        expect(date, isNotNull, reason: input);
        expect(
          DateTime.now().subtract(age).difference(date!).inMinutes,
          0,
          reason: input,
        );
      }
    });

    test('last month and last year match 1 month and 1 year ago', () async {
      for (final unit in ['month', 'year']) {
        final date = await 'last $unit'.asDateTime(logbox: fakeLogBox);

        expect(date, isNotNull, reason: unit);
        expect(
          date,
          await '1 $unit ago'.asDateTime(logbox: fakeLogBox),
          reason: unit,
        );
      }
    });

    test('asDateTime ignores spaces around the date', () async {
      final date = await ' March 05 2024 '.asDateTime(logbox: fakeLogBox);

      expect(date, isNotNull);
      final local = date!.toLocal();
      expect([local.year, local.month, local.day], [2024, 3, 5]);
    });

    test('asDateTime rejects last without a time unit', () async {
      expect(await 'last chapter'.asDateTime(logbox: fakeLogBox), isNull);
    });

    test('asDateTime logs error when parsing fails', () async {
      final date = await 'invalid format'.asDateTime(logbox: fakeLogBox);

      expect(date, isNull);

      final captured = verify(
        () => mockStorage.add(log: captureAny(named: 'log')),
      ).captured;
      expect(captured.last, isA<LogEntryModel>());
      expect((captured.last as LogEntryModel).message, contains('Failed Parsing Date'));
    });
  });
}
