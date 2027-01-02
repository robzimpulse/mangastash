import 'package:flutter/material.dart';

class BottomSheetRoute<T> extends Page<T> {
  const BottomSheetRoute({
    required this.child,
    this.isScrollControlled = false,
    this.draggable = true,
    this.cancelable = true,
    this.barrierColor,
    this.elevation = 0,
    super.key,
    super.name,
    super.arguments,
  });

  final bool isScrollControlled;

  final bool draggable;

  final bool cancelable;

  final Color? barrierColor;

  final double elevation;

  final Widget Function(BuildContext, ScrollController?) child;

  @override
  Route<T> createRoute(BuildContext context) {
    return ModalBottomSheetRoute(
      settings: this,
      isScrollControlled: isScrollControlled,
      isDismissible: cancelable,
      enableDrag: draggable,
      modalBarrierColor: barrierColor,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      elevation: elevation,
      showDragHandle: true,
      // Keeps the sheet below the status bar, also after a rotation (#374).
      useSafeArea: true,
      // Without constraints a sheet is at most 640 wide.
      constraints: const BoxConstraints(),
      builder: (context) => SafeArea(
        child: isScrollControlled
            ? DraggableScrollableSheet(
                expand: false,
                builder: (context, controller) => child(context, controller),
              )
            : child(context, null),
      ),
    );
  }
}
