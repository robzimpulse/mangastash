import 'dart:ui';

import 'package:ui_common/ui_common.dart';

class MangaDetailAppBarWidget extends StatelessWidget {
  const MangaDetailAppBarWidget({
    super.key,
    required this.progress,
    this.background,
    this.actions,
    this.leading,
    this.title,
    this.actionsDecoration,
  });

  final double progress;

  final Widget? background;

  final List<Widget>? actions;

  final Widget? leading;

  final Widget? title;

  final BoxDecoration? actionsDecoration;

  @override
  Widget build(BuildContext context) {
    final background = this.background;
    final actions = this.actions;
    final leading = this.leading;
    final title = this.title;
    final actionsWidth = kMinInteractiveDimension * (actions?.length ?? 0);
    // The title stays out of the way of the buttons: under them, or between them
    // when the header is low.
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return Stack(
      children: [
        if (background != null)
          Positioned.fill(
            child: background,
          ),
        // Comes before the buttons: a title on top of them takes their taps
        // (issue #393).
        if (title != null)
          Positioned(
            left: lerpDouble(
              isLandscape ? kMinInteractiveDimension : 0,
              kMinInteractiveDimension,
              progress,
            ),
            right: lerpDouble(
              isLandscape ? actionsWidth : 0,
              actionsWidth,
              progress,
            ),
            top: 0,
            bottom: 0,
            child: SafeArea(
              child: Container(
                padding: EdgeInsets.lerp(
                  EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: isLandscape ? 0 : 4 + kMinInteractiveDimension,
                  ),
                  EdgeInsets.zero,
                  progress,
                ),
                alignment: Alignment.lerp(
                  Alignment.bottomCenter,
                  Alignment.centerLeft,
                  progress,
                ),
                // Large text and long titles get smaller until they fit.
                child: MediaQuery.withClampedTextScaling(
                  // The limit of Flutter for the title of an app bar.
                  maxScaleFactor: 1.34,
                  child: LayoutBuilder(
                    builder: (context, constraints) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth,
                        ),
                        child: title,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (leading != null)
          Positioned(
            left: 0,
            top: 4,
            child: SafeArea(child: leading),
          ),
        if (actions != null)
          Positioned(
            right: 0,
            top: 4,
            child: SafeArea(
              child: Container(
                decoration: actionsDecoration,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: actions,
                ),
              ),
            ),
          ),
      ],
    );
  }
}