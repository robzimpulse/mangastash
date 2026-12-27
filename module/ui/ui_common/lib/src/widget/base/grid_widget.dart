// GridWidget: paged sliver grid with shimmer loading, an error state and an
// empty state. An error without items replaces the grid; after a failed next
// page the items stay and the error shows under them (issue #322), where
// "Retry" asks for the page again (`onLoadNextPage`). A recrawlable error
// offers "Open Debug Browser" (`onTapRecrawl`), and a script failure naming
// its source also offers "Fix source" (`onTapFixSource`, issue #115). Without
// items, a page that never loaded (`isTransientLoadError`: the script never
// ran) offers "Retry" (`onRefresh`) instead of "Fix source".
//
// The next page is asked for when a scroll ends at the bottom, and also while
// the items do not fill the window (issue #320, `NextPageNotificationWidget`).
// Neither happens while an error shows.
//
// Usage: `GridWidget<T>(itemBuilder: ..., data: ..., error: ...,
// onTapRecrawl: ..., onTapFixSource: ...)`.
import 'package:core_network/core_network.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:sliver_tools/sliver_tools.dart';

import '../../util/fix_source_target.dart';
import 'absorber_offset_mixin.dart';
import 'error_actions_widget.dart';
import 'next_page_notification_widget.dart';
import 'shimmer_loading_widget.dart';

class GridWidget<T> extends StatefulWidget {
  const GridWidget({
    super.key,
    required this.itemBuilder,
    this.pageStorageKey,
    this.onLoadNextPage,
    this.onRefresh,
    this.onTapRecrawl,
    this.onTapFixSource,
    this.absorber,
    this.error,
    this.isLoading = false,
    this.hasNext = false,
    this.data = const [],
    this.emptyText = 'Empty Data',
  });

  final PageStorageKey<String>? pageStorageKey;

  final VoidCallback? onLoadNextPage;

  final RefreshCallback? onRefresh;

  final Widget Function(BuildContext context, T data) itemBuilder;

  final ValueSetter<String>? onTapRecrawl;

  final ValueSetter<FixSourceTarget>? onTapFixSource;

  final SliverOverlapAbsorberHandle? absorber;

  final Exception? error;

  final bool isLoading;

  final bool hasNext;

  final List<T> data;

  /// Shown when there are no items and no error.
  final String emptyText;

  @override
  State<GridWidget<T>> createState() => _GridWidgetState<T>();
}

class _GridWidgetState<T> extends State<GridWidget<T>>
    with AbsorberOffsetMixin {
  @override
  SliverOverlapAbsorberHandle? get absorber => widget.absorber;

  int _crossAxisCount(BuildContext context) {
    final breakpoint = ResponsiveBreakpoints.of(context);
    if (breakpoint.isMobile) return 3;
    if (breakpoint.isTablet) return 5;
    if (breakpoint.isDesktop) return 8;
    return 12;
  }

  @override
  Widget build(BuildContext context) {
    final onRefresh = widget.onRefresh;
    final error = widget.error;

    Widget view = CustomScrollView(
      key: widget.pageStorageKey,
      slivers: [
        SliverToBoxAdapter(
          child: ValueListenableBuilder(
            valueListenable: offset,
            builder: (context, value, _) => SizedBox(height: value),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: MultiSliver(
            children: [
              if (widget.isLoading)
                SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    crossAxisCount: _crossAxisCount(context),
                    childAspectRatio: 100 / 140,
                  ),
                  itemCount: 20,
                  itemBuilder: (context, index) {
                    return LayoutBuilder(
                      builder: (context, constraint) {
                        return ConstrainedBox(
                          constraints: constraint,
                          child: ShimmerLoading.box(
                            radius: 0,
                            isLoading: true,
                            width: double.infinity,
                            height: double.infinity,
                          ),
                        );
                      },
                    );
                  },
                )
              else if (error != null && widget.data.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ErrorActionsWidget(
                        error: error,
                        // A page that never loaded is transient (issue
                        // #115): the script never ran, so offer Retry, not
                        // Fix source.
                        onRetry: isTransientLoadError(error) ? onRefresh : null,
                        onTapRecrawl: widget.onTapRecrawl,
                        onTapFixSource: widget.onTapFixSource,
                      ),
                    ),
                  ),
                )
              else if (widget.data.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            EmojiAsciiEnum.crying.ascii,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.displayMedium,
                          ),
                          Text(
                            widget.emptyText,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    crossAxisCount: _crossAxisCount(context),
                    childAspectRatio: 100 / 140,
                  ),
                  itemCount: widget.data.length,
                  itemBuilder: (context, index) {
                    final value = widget.data.elementAtOrNull(index);
                    if (value == null) return null;
                    return widget.itemBuilder.call(context, value);
                  },
                ),
                if (error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                      // The next page failed: keep the items and ask for the
                      // same page again (issue #322).
                      child: ErrorActionsWidget(
                        error: error,
                        onRetry: widget.hasNext ? widget.onLoadNextPage : null,
                        onTapRecrawl: widget.onTapRecrawl,
                        onTapFixSource: widget.onTapFixSource,
                      ),
                    ),
                  )
                else if (widget.hasNext)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );

    return NextPageNotificationWidget(
      // While an error shows, only "Retry" asks: a scroll to the buttons of
      // the error row must not remove them (issue #322).
      onLoadNextPage: error == null ? widget.onLoadNextPage : null,
      itemCount: widget.data.length,
      canLoadNextPage: widget.hasNext && !widget.isLoading && error == null,
      child: ValueListenableBuilder(
        valueListenable: offset,
        builder: (context, value, child) {
          if (onRefresh == null) return child ?? const SizedBox.shrink();
          return RefreshIndicator(
            onRefresh: onRefresh,
            edgeOffset: value,
            child: child ?? const SizedBox.shrink(),
          );
        },
        child: view,
      ),
    );
  }
}
