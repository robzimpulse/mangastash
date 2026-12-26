// NextPageNotificationWidget: asks for the next page of a paged scroll view.
// It asks when a scroll ends at the bottom, and also when the items do not fill
// the window, because then there is nothing to scroll (issue #320). For that it
// asks once for each item count and window size. A list that gets shorter is a
// new list, so it starts again. The size is that of the window, not of the
// scroll view: a collapsing header changes the latter on each frame.
//
// Usage: `NextPageNotificationWidget(onLoadNextPage: ..., itemCount:
// data.length, canLoadNextPage: hasNext && !isLoading && error == null,
// child: scrollView)`.
import 'package:flutter/widgets.dart';

/// Calls [onLoadNextPage] for the scroll view in [child]; see the file comment.
class NextPageNotificationWidget extends StatefulWidget {
  const NextPageNotificationWidget({
    super.key,
    this.onLoadNextPage,
    this.itemCount = 0,
    this.canLoadNextPage = false,
    required this.child,
  });

  final VoidCallback? onLoadNextPage;

  /// Number of items in the scroll view. A smaller number than before starts
  /// again, as after a refresh.
  final int itemCount;

  /// Whether a request can start without a gesture. Must be false after a
  /// failed request, or the widget would ask again and again.
  final bool canLoadNextPage;

  final Widget child;

  @override
  State<NextPageNotificationWidget> createState() =>
      _NextPageNotificationWidgetState();
}

class _NextPageNotificationWidgetState
    extends State<NextPageNotificationWidget> {
  /// Load-more tolerance in logical pixels. Exact float equality against
  /// [ScrollMetrics.maxScrollExtent] never holds on high-DPI displays where
  /// the resting scroll position lands a fraction of a pixel short (issue
  /// #126), so the trigger compares the clamped [ScrollMetrics.extentAfter]
  /// instead — it is 0 both at the extent and while overscrolled.
  static const double _scrollEndEpsilon = 1.0;

  ScrollableState? _scrollable;

  /// Item count and window size of the last request without a gesture.
  (int, Size)? _asked;

  Size _windowSize = Size.zero;

  bool _isScheduled = false;

  @override
  void didUpdateWidget(covariant NextPageNotificationWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The next page never makes the list shorter, so this cannot loop.
    if (widget.itemCount < oldWidget.itemCount) _asked = null;
    _schedule();
  }

  /// Checks after the frame, when the layout of the new items is known.
  void _schedule() {
    if (_isScheduled || !widget.canLoadNextPage || widget.itemCount == 0) {
      return;
    }
    _isScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isScheduled = false;
      _loadIfNotFull();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _loadIfNotFull() {
    if (!mounted || !widget.canLoadNextPage || widget.itemCount == 0) return;
    final scrollable = _scrollable;
    if (scrollable == null || !scrollable.mounted) return;
    final position = scrollable.position;
    if (!position.hasContentDimensions) return;
    // Only a list with nothing to scroll: at the bottom of a longer list, the
    // end of the scroll asks.
    final range = position.maxScrollExtent - position.minScrollExtent;
    if (range > _scrollEndEpsilon) return;
    final key = (widget.itemCount, _windowSize);
    if (key == _asked) return;
    _asked = key;
    widget.onLoadNextPage?.call();
  }

  @override
  Widget build(BuildContext context) {
    _windowSize = MediaQuery.sizeOf(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _scrollable = Scrollable.maybeOf(notification.context);
          _schedule();
        }
        // The scrollbars above need it too.
        return false;
      },
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          final isAtScrollEnd =
              notification.metrics.extentAfter <= _scrollEndEpsilon;
          if (isAtScrollEnd) widget.onLoadNextPage?.call();
          return true;
        },
        child: widget.child,
      ),
    );
  }
}
