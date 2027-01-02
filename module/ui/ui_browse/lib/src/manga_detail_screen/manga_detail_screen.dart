// MangaDetailScreen: manga header, chapter list and similar manga. A
// scripted-source parse failure in the chapter list or the similar-manga grid
// also offers "Fix source" (issue #115), reported through `onTapFixSource`.
//
// Usage: `MangaDetailScreen.create(locator: locator, source: name,
// mangaId: id, onTapChapter: ..., onTapFixSource: ...)`.
import 'dart:ui';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'manga_detail_screen_cubit.dart';
import 'manga_detail_screen_state.dart';
import 'widgets/chapter_description_widget.dart';
import 'widgets/manga_detail_app_bar_widget.dart';

class MangaDetailScreen extends StatefulWidget {
  const MangaDetailScreen({
    super.key,
    this.onTapChapter,
    this.onTapManga,
    this.onMangaMenu,
    this.onTapSort,
    this.onTapTag,
    this.onTapFixSource,
    required this.imagesCacheManager,
    required this.logBox,
    required this.runOwnWindowUseCase,
  });

  final ValueSetter<Tag>? onTapTag;

  final ValueSetter<FixSourceTarget>? onTapFixSource;

  final ValueSetter<Chapter>? onTapChapter;

  final ValueSetter<Manga>? onTapManga;

  final Future<MangaMenu?>? Function(Manga, bool)? onMangaMenu;

  final Future<ChapterConfig?> Function(ChapterConfig? value)? onTapSort;

  final ImagesCacheManager imagesCacheManager;

  final LogBox logBox;

  /// For the share window, so that it does not lock the app (#301).
  final RunOwnWindowUseCase runOwnWindowUseCase;

  static Widget create({
    required ServiceLocator locator,
    String? source,
    String? mangaId,
    ValueSetter<Tag>? onTapTag,
    ValueSetter<FixSourceTarget>? onTapFixSource,
    ValueSetter<Chapter>? onTapChapter,
    ValueSetter<Manga>? onTapManga,
    Future<MangaMenu?>? Function(Manga, bool)? onMangaMenu,
    Future<ChapterConfig?> Function(ChapterConfig? value)? onTapSort,
  }) {
    return BlocProvider(
      create: (context) {
        final ListenSettingDownloadedOnlyUseCase isDownloaded = locator();
        return MangaDetailScreenCubit(
          initialState: MangaDetailScreenState(
            mangaId: mangaId,
            source: source?.let(Sources.fromName),
            config: ChapterConfig(
              downloaded: isDownloaded.downloadedOnlyState.valueOrNull,
            ),
          ),
          getMangaUseCase: locator(),
          searchChapterUseCase: locator(),
          addToLibraryUseCase: locator(),
          removeFromLibraryUseCase: locator(),
          listenMangaFromLibraryUseCase: locator(),
          listenPrefetchUseCase: locator(),
          prefetchMangaUseCase: locator(),
          prefetchChapterUseCase: locator(),
          downloadUseCase: locator(),
          listenReadHistoryUseCase: locator(),
          listenSearchParameterUseCase: locator(),
          getAllChapterUseCase: locator(),
          searchMangaUseCase: locator(),
          recrawlUseCase: locator(),
          getTagsUseCase: locator(),
          listenDownloadedChapterUseCase: locator(),
        )..init();
      },
      child: MangaDetailScreen(
        imagesCacheManager: locator(),
        onTapChapter: onTapChapter,
        onTapManga: onTapManga,
        onMangaMenu: onMangaMenu,
        onTapSort: onTapSort,
        onTapTag: onTapTag,
        onTapFixSource: onTapFixSource,
        logBox: locator(),
        runOwnWindowUseCase: locator(),
      ),
    );
  }

  @override
  State<MangaDetailScreen> createState() => _MangaDetailScreenState();
}

class _MangaDetailScreenState extends State<MangaDetailScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<MangaDetailScreenState> builder,
    BlocBuilderCondition<MangaDetailScreenState>? buildWhen,
  }) {
    return BlocBuilder<MangaDetailScreenCubit, MangaDetailScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  MangaDetailScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  void _onTapRecrawl({required BuildContext context, required String url}) {
    _cubit(context)?.recrawl(context: context, url: url);
  }

  // [manga] targets the long-pressed similar manga instead of the one on
  // screen; null is the header popup's Download, which always means the manga
  // this screen was opened for.
  void _onTapDownload({
    required BuildContext context,
    required DownloadOption option,
    Manga? manga,
  }) async {
    final cubit = _cubit(context);
    if (cubit == null) return;
    // Both cubit methods return 0 for two opposite situations: the chapter
    // list has nothing left to queue, or their isPrefetchingAll guard
    // rejected this tap because a bulk run is already in flight. The popup
    // stays enabled during a run, so this handler — not the control — has to
    // say which one it is: reporting "Nothing to download" mid-run would be
    // false (#119). The wording stays neutral about who started the run
    // because isPrefetchingAll is also set by prefetch(), which the app bar's
    // cloud-download button drives — "Download already in progress" would
    // name an action this user never started.
    if (cubit.state.isPrefetchingAll) {
      context.showSnackBar(message: 'A bulk download is already running');
      return;
    }
    int enqueued;
    try {
      enqueued =
          manga == null
              ? await cubit.download(option: option)
              // The long-press menu offers no Unread entry and read history
              // is scoped to the manga on screen, so its download is always
              // All — see MangaDetailScreenCubit.downloadManga.
              : await cubit.downloadManga(manga: manga);
    } catch (e, s) {
      // Neither cubit method has a catch of its own, so without this the error
      // escapes the void async caller and the user gets no response at all —
      // spec §4 requires "abort + snackbar, enqueue nothing". The try also
      // wraps the enqueue calls and their state emits, not just the
      // chapter-list fetch, so the snackbar names the action that failed
      // rather than the fetch step it most often fails at. Strip the
      // "Exception: " noise so this reads like the sibling "Failed to add
      // manga: ..." wording in library_manga_screen.
      widget.logBox.log(
        'Download handler failed',
        error: e,
        stackTrace: s,
        extra: {
          'option': option.name,
          'targetMangaId':
              manga?.id ?? cubit.state.manga?.id ?? cubit.state.mangaId,
        },
        name: runtimeType.toString(),
      );
      if (!context.mounted) return;
      final message = e.toString().replaceFirst('Exception: ', '');
      context.showSnackBar(message: 'Failed to download: $message');
      return;
    }
    if (!context.mounted) return;
    if (enqueued == 0) {
      context.showSnackBar(message: 'Nothing to download');
    }
  }

  /// Reports a tap on [tag]. A genre without an id, or a source that cannot
  /// filter by genre, would open the unfiltered list, so this shows a message
  /// instead (#325).
  void _onTapTag({required BuildContext context, required Tag tag}) {
    final filters = _cubit(context)?.state.source?.filters;
    if (filters != null && filters.genres == null) {
      context.showSnackBar(message: 'This source cannot filter by genre.');
      return;
    }
    if (tag.id == null) {
      context.showSnackBar(
        message: 'Could not find this genre. Try again later.',
      );
      return;
    }
    widget.onTapTag?.call(tag);
  }

  void _onTapFilter({
    required BuildContext context,
    required ChapterConfig config,
  }) async {
    final result = await widget.onTapSort?.call(config);
    if (!context.mounted || result == null) return;
    _cubit(context)?.initChapter(config: result);
  }

  void _onLongPressManga({
    required BuildContext context,
    required Manga manga,
    required bool isOnLibrary,
  }) async {
    final result = await widget.onMangaMenu?.call(manga, isOnLibrary);
    if (!context.mounted || result == null) return;
    switch (result) {
      case MangaMenu.download:
        // Routed through _onTapDownload so the long-press menu and the
        // header popup share one handler — including the empty-target
        // snackbar, so this entry point can't silently do nothing (#119).
        // The target travels with the call: this menu is only ever opened on
        // a similar-manga tile, and without the manga argument the handler
        // resolved the manga on screen instead (#119).
        _onTapDownload(
          context: context,
          option: DownloadOption.all,
          manga: manga,
        );
      case MangaMenu.library:
        _onTapAddToLibrary(context: context, manga: manga);
      case MangaMenu.prefetch:
        // The pressed title, not the one on screen (#328). No message: the card
        // of the title shows the spinner.
        _cubit(context)?.prefetchManga(manga: manga);
    }
  }

  void _onTapAddToLibrary({required BuildContext context, Manga? manga}) {
    if (manga == null) return;
    _cubit(context)?.addToLibrary(manga: manga);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MangaDetailScreenCubit, MangaDetailScreenState>(
      listenWhen: (prev, curr) {
        return prev.libraryFailure != curr.libraryFailure;
      },
      listener: (context, state) {
        final failure = state.libraryFailure;
        if (failure == null) return;
        context.showSnackBar(message: failure.message);
      },
      child: ScaffoldScreen(
        body: DefaultTabController(
          length: 3,
          child: NestedScrollView(
            controller: _scrollController,
            headerSliverBuilder: (context, isInnerBoxScrolled) {
              return [
                SliverOverlapAbsorber(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                    context,
                  ),
                  sliver: SliverAppBar(
                    stretch: true,
                    pinned: true,
                    elevation: 0,
                    expandedHeight: MediaQuery.of(context).size.height * 0.4,
                    automaticallyImplyLeading: false,
                    flexibleSpace: FlexibleAppBarBuilder(
                      builder: (context, progress) {
                        final theme = Theme.of(context);
                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: kTextTabBarHeight,
                          ),
                          child: MangaDetailAppBarWidget(
                            progress: progress,
                            background: _appBarBackground(progress: progress),
                            leading: Container(
                              decoration: BoxDecoration(
                                color: Colors.grey.withAlpha(
                                  (lerpDouble(200, 0, progress) ?? 0.0).toInt(),
                                ),
                                borderRadius: const BorderRadius.only(
                                  topRight: Radius.circular(16),
                                  bottomRight: Radius.circular(16),
                                ),
                              ),
                              child: BackButton(
                                color: theme.appBarTheme.iconTheme?.color,
                              ),
                            ),
                            title: _title(progress: progress),
                            actionsDecoration: BoxDecoration(
                              color: Colors.grey.withAlpha(
                                (lerpDouble(200, 0, progress) ?? 0.0).toInt(),
                              ),
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(16),
                                bottomLeft: Radius.circular(16),
                              ),
                            ),
                            actions: [
                              _addToLibraryButton(context: context),
                              _websiteButton(context: context),
                              _shareButton(context: context),
                            ],
                          ),
                        );
                      },
                    ),
                    bottom: DecoratedPreferredSizeWidget(
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                      ),
                      child: TabBar(
                        tabs: [
                          for (final name in const [
                            'Chapter',
                            'Description',
                            'Similar',
                          ])
                            // A tab has a fixed size and cuts large text
                            // (issue #393).
                            Tab(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(name),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ];
            },
            body: _content(),
          ),
        ),
      ),
    );
  }

  Widget _appBarBackground({required double progress}) {
    return _builder(
      buildWhen:
          (prev, curr) =>
              prev.manga?.coverUrl != curr.manga?.coverUrl ||
              prev.isLoadingManga != curr.isLoadingManga ||
              prev.errorManga != curr.errorManga,
      builder: (context, state) {
        final url = state.manga?.coverUrl;
        // Failure means the manga never loaded: a refresh failure over an
        // already-loaded manga keeps its content (and its error surfaces in
        // the chapter lane) — the app bar is only dead when there is
        // nothing to show (issue #216 design, 2026-12-01).
        final failed =
            !state.isLoadingManga && state.manga == null &&
            state.errorManga != null;

        Widget view;
        if (state.isLoadingManga && url == null) {
          view = const Center(
            child: SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(),
            ),
          );
        } else if (url == null) {
          // Loaded without a cover (or failed): the placeholder alone. The
          // failure case gets its message and Reload above the overlays.
          view = const Center(child: Icon(Icons.broken_image_outlined));
        } else {
          view = CachedNetworkImage(
            fit: BoxFit.cover,
            cacheManager: widget.imagesCacheManager,
            imageUrl: url,
            errorWidget: (context, url, error) {
              return ImageInfoWidget.error(url: url, error: error);
            },
            progressIndicatorBuilder: (context, url, progress) {
              return ImageInfoWidget.loading(
                url: url,
                progress: progress.progress,
              );
            },
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: view),
            Positioned.fill(
              child: Opacity(
                opacity: 0.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).scaffoldBackgroundColor,
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.transparent,
                      Theme.of(context).scaffoldBackgroundColor,
                    ],
                  ),
                ),
              ),
            ),
            // Error text (the ListWidget style) + Reload sit ABOVE the dim
            // overlay and gradient, or they would render behind it and
            // never paint. The text scrolls, so Reload always stays in the
            // header, and both are gone before the collapsed header is too
            // low for them (#371).
            if (failed && progress < 0.5)
              Positioned.fill(
                child: Opacity(
                  opacity: 1 - 2 * progress,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: Padding(
                        // Leaves the back button free.
                        padding: const EdgeInsets.symmetric(horizontal: 56),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: SingleChildScrollView(
                                child: Text(
                                  state.errorManga.toString(),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed:
                                  () => _cubit(context)?.init(useCache: false),
                              child: const Text('Reload'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _shareButton({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) => prev.manga != curr.manga,
      builder: (context, state) {
        final uri = state.manga?.webUrl?.let((url) => Uri.tryParse(url));
        if (uri == null) return const SizedBox.shrink();
        return Builder(
          builder: (context) => IconButton(
            icon: Icon(
              Icons.share,
              color: Theme.of(context).appBarTheme.iconTheme?.color,
            ),
            onPressed: () => _onTapShare(context: context, uri: uri),
          ),
        );
      },
    );
  }

  /// [context] is the button's own: an iPad opens the share popover at its
  /// position, and share_plus crashes there without one (issue #268).
  void _onTapShare({required BuildContext context, required Uri uri}) {
    final sharePositionOrigin = context
        .findRenderObject()
        .castOrNull<RenderBox>()
        .let((box) => box.localToGlobal(Offset.zero) & box.size);
    widget.runOwnWindowUseCase.runOwnWindow(
      () => SharePlus.instance.share(
        ShareParams(uri: uri, sharePositionOrigin: sharePositionOrigin),
      ),
    );
  }

  Widget _websiteButton({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) => prev.manga != curr.manga,
      builder: (context, state) {
        final url = state.manga?.webUrl;
        if (url == null) return const SizedBox.shrink();
        return IconButton(
          icon: Icon(
            Icons.web,
            color: Theme.of(context).appBarTheme.iconTheme?.color,
          ),
          onPressed: () => _onTapRecrawl(context: context, url: url),
        );
      },
    );
  }

  Widget _addToLibraryButton({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) {
        return [
          prev.manga != curr.manga,
          prev.isOnLibrary != curr.isOnLibrary,
          // Re-render while the toggle is in flight so the button can
          // disable and block a double-tap (#127).
          prev.pendingLibraryMangaIds != curr.pendingLibraryMangaIds,
        ].contains(true);
      },
      builder: (context, state) {
        if (state.manga == null) return const SizedBox.shrink();
        final isToggleInFlight = state.manga?.id != null &&
            state.pendingLibraryMangaIds.contains(state.manga?.id);
        return IconButton(
          icon: Icon(
            state.isOnLibrary ? Icons.favorite : Icons.favorite_outline,
            color: Theme.of(context).appBarTheme.iconTheme?.color,
          ),
          // Disabled while the toggle is executing — the cubit also
          // no-ops repeat calls as a second line of defense (#127).
          onPressed: isToggleInFlight
              ? null
              : () {
                  final manga = state.manga;
                  if (manga == null) return;
                  _cubit(context)?.addToLibrary(manga: manga);
                },
        );
      },
    );
  }

  Widget _title({required double progress}) {
    return _builder(
      buildWhen: (prev, curr) {
        return [
          prev.isLoadingManga != curr.isLoadingManga,
          prev.manga?.title != curr.manga?.title,
        ].contains(true);
      },
      builder: (context, state) {
        // An empty box would lie above the Reload button (#371).
        if (!state.isLoadingManga && state.manga == null) {
          return const SizedBox.shrink();
        }

        final theme = Theme.of(context);

        return Container(
          alignment: Alignment.lerp(
            Alignment.bottomCenter,
            Alignment.centerLeft,
            progress,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.grey.withAlpha(
                (lerpDouble(50, 0, progress) ?? 0.0).toInt(),
              ),
              borderRadius: BorderRadius.all(
                Radius.circular(lerpDouble(16, 0, progress) ?? 0),
              ),
            ),
            padding: EdgeInsets.lerp(
              const EdgeInsets.all(8),
              EdgeInsets.zero,
              progress,
            ),
            margin: EdgeInsets.only(bottom: lerpDouble(16, 0, progress) ?? 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ShimmerLoading.multiline(
                  isLoading: state.isLoadingManga,
                  width: lerpDouble(300, 100, progress) ?? 300,
                  height: 20,
                  lines: 1,
                  child: Text(
                    state.manga?.title ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.appBarTheme.iconTheme?.color,
                      fontSize: lerpDouble(
                        theme.textTheme.titleLarge?.fontSize ?? 0,
                        theme.textTheme.titleSmall?.fontSize ?? 0,
                        progress,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: lerpDouble(8, 0, progress) ?? 8),
                ShimmerLoading.multiline(
                  isLoading: state.isLoadingManga,
                  width: lerpDouble(300, 100, progress) ?? 300,
                  height: lerpDouble(20, 0, progress) ?? 20,
                  lines: 1,
                  child: Text(
                    // Artist joins the credits line when the source provides
                    // it (issue #131).
                    [
                      state.manga?.source,
                      state.manga?.status,
                      state.manga?.author,
                      state.manga?.artist,
                    ].nonNulls.join(' - '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.appBarTheme.iconTheme?.color,
                      fontSize: lerpDouble(
                        theme.textTheme.labelSmall?.fontSize ?? 0,
                        0,
                        progress,
                      ),
                      // fontSize: theme.textTheme.labelSmall?.fontSize,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content() {
    return TabBarView(
      children: [
        _builder(
          buildWhen: (prev, curr) {
            return [
              prev.mangaId != curr.mangaId,
              prev.isLoadingManga != curr.isLoadingManga,
              prev.errorChapters != curr.errorChapters,
              prev.isLoadingChapters != curr.isLoadingChapters,
              prev.filtered != curr.filtered,
              prev.totalChapter != curr.totalChapter,
              prev.hasNextPageChapter != curr.hasNextPageChapter,
              prev.showsStoredChapters != curr.showsStoredChapters,
              prev.prefetchedChapterIds != curr.prefetchedChapterIds,
              prev.downloadingChapterIds != curr.downloadingChapterIds,
              prev.downloadedChapters != curr.downloadedChapters,
              prev.config != curr.config,
              prev.isPrefetchingAll != curr.isPrefetchingAll,
              // Issue #206: movedHost derives from manga, so the chapter tab
              // must rebuild (and show/hide the banner) when it loads.
              prev.manga != curr.manga,
            ].contains(true);
          },
          builder: (context, state) {
            // Issue #206: a moved manga is frozen — the banner above the
            // stored chapter list explains it. It must be the list's `header`
            // (not a Column sibling): the chapter tab sits at the top of a
            // NestedScrollView body, so a widget outside the list's scroll
            // view is painted behind the collapsing app bar and never seen.
            // Refresh stays wired: the gated use cases make it a no-op.
            final movedHost = state.movedHost;
            // Downloaded chapters come from the database, so the state of the
            // source does not matter for them (#329).
            final showsDownloads = state.showsDownloads;
            final downloadedChapterIds = state.downloadedChapterIds;
            // The source could not be reached: the list is the stored one, and
            // Retry loads it from the source again (#385).
            final showsStored = state.showsStoredChapters && !showsDownloads;
            return ListWidget(
              itemBuilder: (context, data) {
                return ChapterTileWidget.chapter(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  onTap: () => widget.onTapChapter?.call(data),
                  onTapLongPress: () {
                    final chapterId = data.id;
                    if (chapterId == null) return;
                    _cubit(context)?.downloadChapter(chapterId: chapterId);
                  },
                  chapter: data,
                  opacity: data.lastReadAt != null ? 0.5 : 1,
                  isPrefetching:
                      state.prefetchedChapterIds.contains(data.id) ||
                      state.downloadingChapterIds.contains(data.id),
                  isDownloaded: downloadedChapterIds.contains(data.id),
                  lastReadAt: data.lastReadAt,
                );
              },
              pageStorageKey: PageStorageKey('chapter-list-${state.mangaId}'),
              absorber: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              header: movedHost != null
                  ? SourceMovedBannerWidget(
                      sourceName: state.source?.name ?? '',
                      host: movedHost,
                    )
                  : showsStored
                  ? StoredChaptersBannerWidget(
                      sourceName: state.source?.name ?? '',
                      onRetry: () => _cubit(context)?.initChapter(),
                    )
                  : null,
              onLoadNextPage: showsDownloads
                  ? null
                  : showsStored
                  ? () => _cubit(context)?.initChapter()
                  : () => _cubit(context)?.nextChapter(),
              onRefresh: () async {
                await _cubit(context)?.initChapter(refresh: true);
              },
              onTapRecrawl: (url) => _onTapRecrawl(context: context, url: url),
              onTapFixSource: widget.onTapFixSource,
              onTapDownload: (option) {
                _onTapDownload(context: context, option: option);
              },
              onTapFilter: () {
                _onTapFilter(context: context, config: state.config);
              },
              onTapPrefetch: () => _cubit(context)?.prefetch(),
              isPrefetchingAll: state.isPrefetchingAll,
              error: showsDownloads ? null : state.errorChapters,
              isLoading: showsDownloads
                  ? state.downloadedChapters == null
                  : state.isLoadingChapters || state.isLoadingManga,
              hasNext:
                  !showsDownloads && (state.hasNextPageChapter || showsStored),
              data: state.filtered,
              total: showsDownloads
                  ? downloadedChapterIds.length
                  : state.totalChapter ?? 0,
            );
          },
        ),
        _builder(
          buildWhen: (prev, curr) {
            return [
              prev.manga != curr.manga,
              prev.isLoadingManga != curr.isLoadingManga,
            ].contains(true);
          },
          builder: (context, state) {
            return ChapterDescriptionWidget(
              absorber: NestedScrollView.sliverOverlapAbsorberHandleFor(
                context,
              ),
              isLoading: state.isLoadingManga,
              tags: [...?state.manga?.tags],
              description: state.manga?.description,
              onTapTag: (tag) => _onTapTag(context: context, tag: tag),
            );
          },
        ),
        _builder(
          buildWhen: (prev, curr) {
            return [
              prev.mangaId != curr.mangaId,
              prev.isLoadingManga != curr.isLoadingManga,
              prev.similarManga != curr.similarManga,
              prev.errorSimilarManga != curr.errorSimilarManga,
              prev.isLoadingSimilarManga != curr.isLoadingSimilarManga,
              prev.hasNextPageSimilarManga != curr.hasNextPageSimilarManga,
              prev.prefetchedMangaIds != curr.prefetchedMangaIds,
              prev.libraryMangaIds != curr.libraryMangaIds,
            ].contains(true);
          },
          builder: (context, state) {
            return GridWidget(
              itemBuilder: (context, data) {
                return MangaItemWidget(
                  manga: data,
                  cacheManager: widget.imagesCacheManager,
                  onTap: () => widget.onTapManga?.call(data),
                  onLongPress: () {
                    _onLongPressManga(
                      context: context,
                      manga: data,
                      isOnLibrary: state.libraryMangaIds.contains(data.id),
                    );
                  },
                  isOnLibrary: state.libraryMangaIds.contains(data.id),
                  isPrefetching: state.prefetchedMangaIds.contains(data.id),
                );
              },
              pageStorageKey: PageStorageKey('similar-manga-${state.mangaId}'),
              absorber: NestedScrollView.sliverOverlapAbsorberHandleFor(
                context,
              ),
              onRefresh: () async {
                await _cubit(context)?.initSimilarManga(refresh: true);
              },
              onLoadNextPage: () => _cubit(context)?.nextSimilarManga(),
              onTapRecrawl: (url) => _onTapRecrawl(context: context, url: url),
              onTapFixSource: widget.onTapFixSource,
              error: state.errorSimilarManga,
              isLoading: state.isLoadingSimilarManga || state.isLoadingManga,
              hasNext: state.hasNextPageSimilarManga,
              data: state.similarManga,
            );
          },
        ),
      ],
    );
  }
}
