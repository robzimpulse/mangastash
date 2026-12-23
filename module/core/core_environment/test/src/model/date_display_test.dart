// DateDisplay: the text of a date, relative or in the chosen format (#120).
//
// Run with: fvm flutter test test/src/model/date_display_test.dart
// Also with TZ=Asia/Jakarta: in UTC the local time test proves nothing.
import 'package:core_environment/core_environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final date = DateTime(2026, 12, 3, 9);

  test('each format gives its text', () {
    expect(
      [for (final format in DateDisplayFormat.values) format.format(date)],
      ['3 Dec 2026', '03/12/2026', '12/03/2026', '2026-12-03'],
    );
  });

  test('a UTC date shows the day of the local time zone', () {
    final utc = DateTime.utc(2026, 12, 3, 23, 30);

    for (final format in DateDisplayFormat.values) {
      expect(format.format(utc), format.format(utc.toLocal()));
    }
    if (utc.toLocal().day == 4) {
      expect(DateDisplayFormat.yearMonthDay.format(utc), '2026-12-04');
    }
  });

  test('the default is relative', () {
    expect(const DateDisplay().text(date), date.readableFormat);
  });

  test('not relative uses the chosen format', () {
    const display = DateDisplay(isRelative: false);

    expect(display.text(date), '3 Dec 2026');
    expect(
      display.copyWith(format: DateDisplayFormat.dayMonthYear).text(date),
      '03/12/2026',
    );
  });
}
