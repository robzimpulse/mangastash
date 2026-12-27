import 'package:core_storage/core_storage.dart';
import 'package:ui_common/ui_common.dart';

/// One page of a chapter in the reader. A page that failed to load shows the
/// error and a "Retry" button that loads only this page again (#331).
///
/// The page view builds each page once and keeps it, so a new state of the
/// screen cannot refresh a failed page. This widget counts the attempts itself.
///
/// Usage: `ReaderPageWidget(url: url, cacheManager: imagesCacheManager,
/// onShown: ...)` in the `pageBuilder` of the page view.
class ReaderPageWidget extends StatefulWidget {
  const ReaderPageWidget({
    super.key,
    required this.url,
    required this.cacheManager,
    this.onShown,
  });

  final String url;

  final ImagesCacheManager cacheManager;

  /// Called each time the loaded image is built, never for a failed page
  /// (issue #324).
  final VoidCallback? onShown;

  @override
  State<ReaderPageWidget> createState() => _ReaderPageWidgetState();
}

class _ReaderPageWidgetState extends State<ReaderPageWidget> {
  int _attempt = 0;

  /// True while Retry loads a new copy of a downloaded page (#321).
  bool _isRefreshing = false;

  Future<void> _retry() async {
    setState(() => _isRefreshing = true);
    try {
      // The saved file can be the problem, for example a damaged one.
      await widget.cacheManager.refresh(widget.url);
    } catch (_) {
      // The page loads again anyway, and shows its own error if it fails.
    }
    if (!mounted) return;
    setState(() {
      _attempt++;
      _isRefreshing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isRefreshing) return ImageInfoWidget.loading(url: widget.url);

    return CachedNetworkImage(
      // A new key starts a new load.
      key: ValueKey(_attempt),
      imageUrl: widget.url,
      cacheManager: widget.cacheManager,
      // The Image is the one that CachedNetworkImage builds by default.
      imageBuilder: (context, provider) {
        widget.onShown?.call();
        return Image(
          image: provider,
          filterQuality: FilterQuality.low,
        );
      },
      errorWidget: (context, url, error) {
        return ImageInfoWidget.error(
          url: url,
          error: error,
          onTapRefresh: _retry,
        );
      },
      progressIndicatorBuilder: (context, url, progress) {
        return ImageInfoWidget.loading(
          url: url,
          progress: progress.progress,
        );
      },
    );
  }
}
