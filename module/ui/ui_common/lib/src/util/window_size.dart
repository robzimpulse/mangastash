import 'package:flutter/widgets.dart';

/// The size class of the window, from its width.
///
/// The width is known in the first picture and directly after a rotation.
/// `ResponsiveBreakpoints` is one picture late in both cases (#391), so use
/// this for a layout: `WindowSize.of(context) == WindowSize.phone`.
enum WindowSize {
  phone(450),
  tablet(800),
  desktop(1280),
  large(double.infinity);

  const WindowSize(this.maxWidth);

  /// The widest window of this class. The breakpoints of `AppsScreen` have the
  /// same limits.
  final double maxWidth;

  /// The size class of the window of [context], which rebuilds with its size.
  static WindowSize of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return values.firstWhere((e) => width <= e.maxWidth);
  }
}
