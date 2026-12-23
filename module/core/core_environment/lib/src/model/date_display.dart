// DateDisplay: how the app shows a date (#120). Relative ("3 months ago") or in
// one of the formats of DateDisplayFormat.
//
// Usage: `DateDisplayScope.of(context).text(date)` in a widget (ui_common);
// ListenDateDisplayUseCase / UpdateDateDisplayUseCase read and change it.
import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

import '../extension/readable_date_format_extension.dart';

/// The formats of a date that is not shown as a relative one. The setting is
/// stored by name, so do not rename a value.
enum DateDisplayFormat {
  dayMonthName('d MMM yyyy'),
  dayMonthYear('dd/MM/yyyy'),
  monthDayYear('MM/dd/yyyy'),
  yearMonthDay('yyyy-MM-dd');

  const DateDisplayFormat(this.pattern);

  /// Pattern for [DateFormat].
  final String pattern;

  /// The day of [date] in the local time zone, with English month names.
  String format(DateTime date) {
    return DateFormat(pattern, 'en_US').format(date.toLocal());
  }
}

/// The date setting of the user. [format] is used only when [isRelative] is
/// false.
class DateDisplay extends Equatable {
  const DateDisplay({
    this.isRelative = true,
    this.format = DateDisplayFormat.dayMonthName,
  });

  final bool isRelative;

  final DateDisplayFormat format;

  /// The text to show for [date].
  String text(DateTime date) {
    return isRelative ? date.readableFormat : format.format(date);
  }

  DateDisplay copyWith({bool? isRelative, DateDisplayFormat? format}) {
    return DateDisplay(
      isRelative: isRelative ?? this.isRelative,
      format: format ?? this.format,
    );
  }

  @override
  List<Object?> get props => [isRelative, format];
}
