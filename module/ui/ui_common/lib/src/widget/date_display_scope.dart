// DateDisplayScope: gives the date setting of the user to all widgets below it
// (#120). AppsScreen puts one above all routes.
//
// Usage: `Text(DateDisplayScope.of(context).text(date))`.
import 'package:core_environment/core_environment.dart';
import 'package:flutter/widgets.dart';

class DateDisplayScope extends InheritedWidget {
  const DateDisplayScope({
    super.key,
    required this.display,
    required super.child,
  });

  final DateDisplay display;

  /// The setting for [context], which builds again when it changes. Without a
  /// scope above [context] it is the default: relative dates.
  static DateDisplay of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<DateDisplayScope>()
            ?.display ??
        const DateDisplay();
  }

  @override
  bool updateShouldNotify(DateDisplayScope oldWidget) {
    return display != oldWidget.display;
  }
}
