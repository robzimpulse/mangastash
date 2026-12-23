// AbsorberOffsetMixin: keeps the top spacer of a scroll view inside a
// NestedScrollView as high as the pinned app bar above it. Shared by
// GridWidget and ListWidget.
//
// Usage: mix it into the State, return the widget's handle from [absorber],
// and give the spacer the height [offset].
import 'package:flutter/widgets.dart';

/// Tracks the extent of [absorber] in [offset]; see the file comment.
mixin AbsorberOffsetMixin<T extends StatefulWidget> on State<T> {
  /// Height of the overlap that [absorber] reports; 0 without a handle.
  final ValueNotifier<double> offset = ValueNotifier(0);

  /// The overlap handle of the current widget.
  SliverOverlapAbsorberHandle? get absorber;

  SliverOverlapAbsorberHandle? _handle;

  bool _isSyncScheduled = false;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_handle == absorber) return;
    _handle?.removeListener(_scheduleSync);
    _attach();
  }

  @override
  void dispose() {
    _handle?.removeListener(_scheduleSync);
    offset.dispose();
    super.dispose();
  }

  void _attach() {
    final handle = _handle = absorber;
    offset.value = handle?.layoutExtent ?? 0;
    if (handle == null) return;
    handle.addListener(_scheduleSync);
    // The app bar may not have its first layout yet.
    _scheduleSync();
  }

  /// The handle notifies before it has the new value, and during layout, so
  /// the value is read once after the frame (issue #268).
  void _scheduleSync() {
    if (_isSyncScheduled) return;
    _isSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isSyncScheduled = false;
      if (!mounted) return;
      offset.value = _handle?.layoutExtent ?? 0;
    });
  }
}
