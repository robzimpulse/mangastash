// BrowseMangaScreen: browse/search screen of one source — a paged manga
// grid with filter, search and library/prefetch actions, plus an
// "open in browser" action that re-crawls the source's search page
// (resolved through the source's searchUrl script, issue #115).
//
// A scripted-source parse failure also offers "Fix source" (issue #115),
// reported through `onTapFixSource`.
//
// The favorite and update buttons show only when the source has that sort,
// and `onTapFilter` gets the source's filters as its third argument (null:
// every filter), issue #325.
//
// Usage: `BrowseMangaScreen.create(locator: locator, source: name,
// onTapManga: ..., onTapFilter: ..., onTapMangaMenu: ...,
// onTapFixSource: ...)`.
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'browse_manga_screen_cubit.dart';
import 'browse_manga_screen_state.dart';

class BrowseMangaScreen extends StatefulWidget {
  const BrowseMangaScreen({
    super.key,
    required this.imagesCacheManager,
    this.onTapManga,
    this.onTapFilter,
    this.onTapMangaMenu,
    this.onTapFixSource,
  });

  final Function(Manga, SearchMangaParameter)? onTapManga;

  final Future<SearchMangaParameter?>? Function(
    SearchMangaParameter? value,
    List<Tag> availableTags,
    SourceFilters? filters,
  )?
  onTapFilter;

  final Future<MangaMenu?> Function(bool)? onTapMangaMenu;

  final ValueSetter<FixSourceTarget>? onTapFixSource;

  final ImagesCacheManager imagesCacheManager;

  static Widget create({
    required ServiceLocator locator,
    Function(Manga, SearchMangaParameter)? onTapManga,
    Future<SearchMangaParameter?>? Function(
      SearchMangaParameter? value,
      List<Tag> availableTags,
      SourceFilters? filters,
    )?
    onTapFilter,
    Future<MangaMenu?> Function(bool)? onTapMangaMenu,
    ValueSetter<FixSourceTarget>? onTapFixSource,
    String? source,
    String? tagId,
  }) {
    return BlocProvider(
      create: (context) {
        return BrowseMangaScreenCubit(
          initialState: BrowseMangaScreenState(
            source: source?.let(Sources.fromName),
            parameter: SearchMangaParameter(
              includedTags: tagId.let((e) => [e]),
            ),
          ),
          searchMangaUseCase: locator(),
          listenMangaFromLibraryUseCase: locator(),
          addToLibraryUseCase: locator(),
          removeFromLibraryUseCase: locator(),
          prefetchMangaUseCase: locator(),
          listenPrefetchMangaUseCase: locator(),
          prefetchChapterUseCase: locator(),
          downloadUseCase: locator(),
          listenSearchParameterUseCase: locator(),
          getTagsUseCase: locator(),
          recrawlUseCase: locator(),
          logBox: locator(),
        )..init();
      },
      child: BrowseMangaScreen(
        imagesCacheManager: locator(),
        onTapManga: onTapManga,
        onTapFilter: onTapFilter,
        onTapMangaMenu: onTapMangaMenu,
        onTapFixSource: onTapFixSource,
      ),
    );
  }

  @override
  State<BrowseMangaScreen> createState() => _BrowseMangaScreenState();
}

class _BrowseMangaScreenState extends State<BrowseMangaScreen> {
  final TextEditingController _searchController = TextEditingController();

  final FocusNode _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  BrowseMangaScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<BrowseMangaScreenState> builder,
    BlocBuilderCondition<BrowseMangaScreenState>? buildWhen,
  }) {
    return BlocBuilder<BrowseMangaScreenCubit, BrowseMangaScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  BlocConsumer _consumer({
    required BlocWidgetBuilder<BrowseMangaScreenState> builder,
    BlocBuilderCondition<BrowseMangaScreenState>? buildWhen,
    required BlocWidgetListener<BrowseMangaScreenState> listener,
    BlocListenerCondition<BrowseMangaScreenState>? listenWhen,
  }) {
    return BlocConsumer<BrowseMangaScreenCubit, BrowseMangaScreenState>(
      buildWhen: buildWhen,
      builder: builder,
      listener: listener,
      listenWhen: listenWhen,
    );
  }

  void _onTapMenu({
    required BuildContext context,
    required Manga manga,
    required bool isOnLibrary,
  }) async {
    final result = await widget.onTapMangaMenu?.call(isOnLibrary);

    if (result == null || !context.mounted) return;

    switch (result) {
      case MangaMenu.download:
        _cubit(context)?.download(manga: manga);
      case MangaMenu.library:
        _cubit(context)?.addToLibrary(manga: manga);
      case MangaMenu.prefetch:
        _cubit(context)?.prefetch(manga: manga);
    }
  }

  void _onTapRecrawl({required BuildContext context, required String url}) {
    _cubit(context)?.recrawl(context: context, url: url);
  }

  /// Resolves the source's search URL (a script call, issue #115) and
  /// opens it for a re-crawl; a failing searchUrl script leaves the screen
  /// as it is — the search itself already reports that error.
  void _onTapOpenSource({
    required BuildContext context,
    required SourceExternal source,
    required SearchMangaParameter parameter,
  }) async {
    final String url;
    try {
      url = await source.searchUrl(parameter: parameter);
    } catch (_) {
      return;
    }
    if (!context.mounted) return;
    _onTapRecrawl(context: context, url: url);
  }

  Widget _menuSource({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) {
        return [
          prev.source != curr.source,
          prev.parameter != curr.parameter,
        ].contains(true);
      },
      builder: (context, state) {
        final source = state.source;
        if (source == null || source.builtIn) return const SizedBox.shrink();

        return IconButton(
          icon: const Icon(Icons.open_in_browser),
          onPressed: () => _onTapOpenSource(
            context: context,
            source: source,
            parameter: state.parameter.copyWith(page: 1),
          ),
        );
      },
    );
  }

  Widget _menuSearch({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) => prev.isSearchActive != curr.isSearchActive,
      builder: (context, state) {
        return IconButton(
          icon: Icon(state.isSearchActive ? Icons.close : Icons.search),
          onPressed: () {
            _cubit(context)?.update(isSearchActive: !state.isSearchActive);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<BrowseMangaScreenCubit, BrowseMangaScreenState>(
      listenWhen: (prev, curr) {
        return prev.libraryFailure != curr.libraryFailure;
      },
      listener: (context, state) {
        final failure = state.libraryFailure;
        if (failure == null) return;
        context.showSnackBar(message: failure.message);
      },
      child: ScaffoldScreen(
        appBar: AppBar(
          title: _title(context),
          actions: [
            _menuSearch(context: context),
            _menuSource(context: context),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(44),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 44),
              child: Container(
                color: Theme.of(context).appBarTheme.backgroundColor,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                child: _menus(context),
              ),
            ),
          ),
        ),
        body: _content(context),
      ),
    );
  }

  Widget _menus(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.appBarTheme.iconTheme?.color;
    final labelStyle = theme.textTheme.labelSmall;
    final buttonStyle = theme.outlinedButtonTheme.style?.copyWith(
      visualDensity: VisualDensity.compact,
      side: WidgetStatePropertyAll(
        const BorderSide(width: 1).copyWith(color: color),
      ),
    );

    final List<Widget> menus = [
      _builder(
        buildWhen: (prev, curr) {
          return [
            prev.isFavoriteActive != curr.isFavoriteActive,
            prev.parameter != curr.parameter,
            prev.source != curr.source,
          ].contains(true);
        },
        builder: (context, state) {
          if (!state.supportsOrder(SearchOrders.rating)) {
            return const SizedBox.shrink();
          }
          return IconButton.outlined(
            style: buttonStyle?.copyWith(
              backgroundColor:
                  state.isFavoriteActive
                      ? const WidgetStatePropertyAll(Colors.grey)
                      : null,
            ),
            icon: Icon(Icons.favorite, color: color),
            onPressed: () {
              _cubit(context)?.init(
                parameter: state.parameter.copyWith(
                  orders: Map.fromEntries([
                    MapEntry(
                      state.isFavoriteActive
                          ? SearchOrders.relevance
                          : SearchOrders.rating,
                      OrderDirections.descending,
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
      _builder(
        buildWhen: (prev, curr) {
          return [
            prev.isUpdatedActive != curr.isUpdatedActive,
            prev.parameter != curr.parameter,
            prev.source != curr.source,
          ].contains(true);
        },
        builder: (context, state) {
          if (!state.supportsOrder(SearchOrders.updatedAt)) {
            return const SizedBox.shrink();
          }
          return IconButton.outlined(
            style: buttonStyle?.copyWith(
              backgroundColor:
                  state.isUpdatedActive
                      ? const WidgetStatePropertyAll(Colors.grey)
                      : null,
            ),
            icon: Icon(Icons.update, color: color),
            onPressed: () {
              _cubit(context)?.init(
                parameter: state.parameter.copyWith(
                  orders: Map.fromEntries([
                    MapEntry(
                      state.isUpdatedActive
                          ? SearchOrders.relevance
                          : SearchOrders.updatedAt,
                      OrderDirections.descending,
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
      _builder(
        buildWhen: (prev, curr) {
          return [
            prev.parameter != curr.parameter,
            prev.isFilterActive != curr.isFilterActive,
            prev.tags != curr.tags,
            prev.source != curr.source,
          ].contains(true);
        },
        builder: (context, state) {
          return OutlinedButton.icon(
            style: buttonStyle?.copyWith(
              backgroundColor:
                  state.isFilterActive
                      ? const WidgetStatePropertyAll(Colors.grey)
                      : null,
            ),
            icon: Icon(Icons.filter_list, color: color),
            label: Text('Filter', style: labelStyle?.copyWith(color: color)),
            onPressed: () async {
              final result = await widget.onTapFilter?.call(
                state.parameter,
                state.tags,
                state.source?.filters,
              );
              if (context.mounted && result != null) {
                _cubit(context)?.init(parameter: result);
              }
            },
          );
        },
      ),
    ];

    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: menus.intersperse(const SizedBox(width: 4)).toList(),
      ),
    );
  }

  Widget _title(BuildContext context) {
    return _consumer(
      listenWhen: (prev, curr) => prev.isSearchActive != curr.isSearchActive,
      listener: (context, state) {
        state.isSearchActive
            ? _searchFocusNode.requestFocus()
            : _searchFocusNode.unfocus();
        // Opening the field only focuses it — re-initialising here would
        // wipe an active title filter with the (still empty) controller
        // text and refetch for nothing (#128). Submitting (onSubmitted)
        // and closing the field are the only paths that re-init; closing
        // exits search mode, resetting the query to unfiltered browse.
        if (!state.isSearchActive) {
          // The field must agree with the reset query — without this the
          // controller keeps the old text and a submit -> close -> reopen
          // shows a populated field over unfiltered results (review on
          // #174).
          _searchController.clear();
          _cubit(context)?.init(
            parameter: state.parameter.copyWith(title: ''),
          );
        }
      },
      buildWhen: (prev, curr) {
        return [
          prev.source != curr.source,
          prev.isSearchActive != curr.isSearchActive,
          prev.parameter != curr.parameter,
        ].contains(true);
      },
      builder: (context, state) {
        if (state.isSearchActive) {
          return Container(
            alignment: Alignment.centerLeft,
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              decoration: InputDecoration(
                hintText: 'Search...',
                filled: false,
                border: InputBorder.none,
                hintStyle: DefaultTextStyle.of(context).style,
              ),
              cursorColor: DefaultTextStyle.of(context).style.color,
              style: DefaultTextStyle.of(context).style,
              onSubmitted: (value) {
                final parameter = state.parameter.copyWith(title: value);
                _cubit(context)?.init(parameter: parameter);
              },
            ),
          );
        }

        return Text(state.source?.name ?? '');
      },
    );
  }

  Widget _content(BuildContext context) {
    return _builder(
      buildWhen: (prev, curr) {
        return [
          prev.isLoading != curr.isLoading,
          prev.error != curr.error,
          prev.mangas != curr.mangas,
          prev.libraryMangaIds != curr.libraryMangaIds,
          prev.parameter != curr.parameter,
          prev.prefetchedMangaIds != curr.prefetchedMangaIds,
          prev.hasNextPage != curr.hasNextPage,
        ].contains(true);
      },
      builder: (context, state) {
        return GridWidget<Manga>(
          itemBuilder: (context, data) {
            return MangaItemWidget(
              manga: data,
              cacheManager: widget.imagesCacheManager,
              onTap: () => widget.onTapManga?.call(data, state.parameter),
              onLongPress: () {
                _onTapMenu(
                  context: context,
                  manga: data,
                  isOnLibrary: state.libraryMangaIds.contains(data.id),
                );
              },
              isOnLibrary: state.libraryMangaIds.contains(data.id),
              isPrefetching: state.prefetchedMangaIds.contains(data.id),
            );
          },
          onLoadNextPage: () async => await _cubit(context)?.next(),
          onRefresh: () async => await _cubit(context)?.init(refresh: true),
          onTapRecrawl: (url) => _onTapRecrawl(context: context, url: url),
          onTapFixSource: widget.onTapFixSource,
          error: state.error,
          isLoading: state.isLoading,
          hasNext: state.hasNextPage,
          data: state.mangas,
        );
      },
    );
  }
}
