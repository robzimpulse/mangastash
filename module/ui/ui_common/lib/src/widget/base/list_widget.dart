// ListWidget: chapter-list sliver with a header (count, download, prefetch,
// filter), shimmer loading, an error state and an empty state. An error without
// items replaces the list; after a failed next page the items stay and the
// error shows under them (issue #322), where "Retry" asks for the page again
// (`onLoadNextPage`). A recrawlable error offers "Open Debug Browser"
// (`onTapRecrawl`), and a script failure naming its source also offers
// "Fix source" (`onTapFixSource`, issue #115). Without items, a page that
// never loaded (`isTransientLoadError`: the script never ran) offers "Retry"
// (`onRefresh`) instead of "Fix source".
//
// The next page is asked for when a scroll ends at the bottom, and also while
// the items do not fill the window (issue #320, `NextPageNotificationWidget`).
// Neither happens while an error shows.
//
// Usage: `ListWidget<T>(itemBuilder: ..., data: ..., error: ...,
// onTapRecrawl: ..., onTapFixSource: ...)`.
import 'package:core_network/core_network.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:sliver_tools/sliver_tools.dart';

import '../../util/fix_source_target.dart';
import '../base/absorber_offset_mixin.dart';
import '../base/error_actions_widget.dart';
import '../base/next_page_notification_widget.dart';
import '../base/shimmer_loading_widget.dart';

class ListWidget<T> extends StatefulWidget {
  const ListWidget({
    super.key,
    required this.itemBuilder,
    this.pageStorageKey,
    this.onLoadNextPage,
    this.onRefresh,
    this.absorber,
    this.header,
    this.error,
    this.isLoading = true,
    this.hasNext = false,
    this.data = const [],
    this.onTapRecrawl,
    this.onTapFixSource,
    this.total = 0,
    this.onTapDownload,
    this.onTapFilter,
    this.onTapPrefetch,
    this.isPrefetchingAll = false,
  });

  final PageStorageKey<String>? pageStorageKey;

  final VoidCallback? onLoadNextPage;

  final ValueSetter<DownloadOption>? onTapDownload;

  final VoidCallback? onTapFilter;

  final VoidCallback? onTapPrefetch;

  /// While true the prefetch-all action is executing; the header's prefetch
  /// button renders disabled so repeat taps cannot flood the job queue
  /// (issue #127). Purely presentational — callers must still guard
  /// re-entry in their cubit.
  final bool isPrefetchingAll;

  final RefreshCallback? onRefresh;

  final ValueSetter<String>? onTapRecrawl;

  final ValueSetter<FixSourceTarget>? onTapFixSource;

  final SliverOverlapAbsorberHandle? absorber;

  /// Optional widget pinned to the top of the list content, rendered below the
  /// overlap spacer so it starts under a NestedScrollView's pinned header and
  /// scrolls with the list. Used for the moved-source banner (issue #206): a
  /// widget placed outside this scroll view would be painted behind the
  /// collapsing app bar and be invisible.
  final Widget? header;

  final Exception? error;

  final bool isLoading;

  final bool hasNext;

  final List<T> data;

  final Widget Function(BuildContext context, T data) itemBuilder;

  final int total;

  @override
  State<ListWidget<T>> createState() => _ListWidgetState<T>();
}

class _ListWidgetState<T> extends State<ListWidget<T>>
    with AbsorberOffsetMixin {
  @override
  SliverOverlapAbsorberHandle? get absorber => widget.absorber;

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
        if (widget.header != null)
          SliverToBoxAdapter(child: widget.header),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: MultiSliver(
            children: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: widget.isLoading ? 12 : 0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ShimmerLoading.multiline(
                            isLoading: widget.isLoading,
                            width: 50,
                            height: 15,
                            lines: 1,
                            // Large text gets smaller until it fits beside the
                            // buttons (issue #393).
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${widget.total} Chapters',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ),
                        ),
                      ),
                      ShimmerLoading.multiline(
                        isLoading: widget.isLoading,
                        width: 56,
                        height: 24,
                        lines: 1,
                        child: PopupMenuButton<DownloadOption>(
                          icon: const Icon(Icons.download),
                          onSelected: (value) => widget.onTapDownload?.call(
                            value,
                          ),
                          itemBuilder: (context) => [
                            ...DownloadOption.values.map(
                              (e) => PopupMenuItem<DownloadOption>(
                                value: e,
                                child: Text(e.value),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.isLoading) const SizedBox(width: 4),
                      ShimmerLoading.multiline(
                        isLoading: widget.isLoading,
                        width: 56,
                        height: 24,
                        lines: 1,
                        child: IconButton(
                          icon: const Icon(Icons.cloud_download),
                          // Disabled while a prefetch-all run is in flight
                          // (#127).
                          onPressed: widget.isPrefetchingAll
                              ? null
                              : () => widget.onTapPrefetch?.call(),
                        ),
                      ),
                      if (widget.isLoading) const SizedBox(width: 4),
                      ShimmerLoading.multiline(
                        isLoading: widget.isLoading,
                        width: 56,
                        height: 24,
                        lines: 1,
                        child: IconButton(
                          icon: const Icon(Icons.filter_list),
                          onPressed: () => widget.onTapFilter?.call(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.isLoading)
                SliverList.separated(
                  itemBuilder: (context, index) => ShimmerLoading.multiline(
                    isLoading: true,
                    width: double.infinity,
                    height: 15,
                    lines: 3,
                  ),
                  separatorBuilder: (context, index) => const SizedBox(
                    height: 4,
                  ),
                  itemCount: 30,
                )
              else if (error != null && widget.data.isEmpty) ...[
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
                ),
              ] else if (widget.data.isEmpty) ...[
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('No Chapter', textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                ),
              ] else ...[
                SliverList.separated(
                  itemBuilder: (context, index) {
                    final item = widget.data.elementAtOrNull(index);
                    if (item == null) return null;
                    return widget.itemBuilder.call(context, item);
                  },
                  separatorBuilder: (context, index) => const Divider(
                    height: 1,
                  ),
                  itemCount: widget.data.length,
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
                      child: Center(
                        child: CircularProgressIndicator(),
                      ),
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
