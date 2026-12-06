// SearchMangaScreen: multi-source search screen hosting one MangaGridWidget per
// enabled source. `onTapFixSource` is forwarded to each grid (issue #115).
//
// Usage: `SearchMangaScreen.create(locator: locator, onTapManga: ...,
// onTapMangaMenu: ..., onTapFilter: ..., onTapFixSource: ...)`.
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:feature_common/feature_common.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';

import '../widget/manga_grid_widget/manga_grid_widget.dart';
import 'search_manga_screen_cubit.dart';
import 'search_manga_screen_state.dart';

class SearchMangaScreen extends StatefulWidget {
  const SearchMangaScreen({
    super.key,
    required this.imagesCacheManager,
    required this.widgetBuilder,
    this.onTapFilter,
    this.onTapBrowseSources,
  });

  final ImagesCacheManager imagesCacheManager;

  final Widget Function(SourceExternal, SearchMangaScreenCubit) widgetBuilder;

  final Future<SearchMangaParameter?>? Function(SearchMangaParameter? value)?
  onTapFilter;

  final VoidCallback? onTapBrowseSources;

  static Widget create({
    required ServiceLocator locator,
    void Function(Manga, SearchMangaParameter)? onTapManga,
    Future<MangaMenu?> Function(bool)? onTapMangaMenu,
    Future<SearchMangaParameter?>? Function(SearchMangaParameter? value)?
    onTapFilter,
    VoidCallback? onTapBrowseSources,
    ValueSetter<FixSourceTarget>? onTapFixSource,
  }) {
    return BlocProvider(
      create: (context) {
        return SearchMangaScreenCubit(
          listenSourceUseCase: locator(),
          listenSearchParameterUseCase: locator(),
        );
      },
      child: SearchMangaScreen(
        imagesCacheManager: locator(),
        onTapFilter: onTapFilter,
        onTapBrowseSources: onTapBrowseSources,
        widgetBuilder: (source, cubit) {
          return MangaGridWidget.create(
            locator: locator,
            source: source,
            parent: cubit,
            onTapManga: onTapManga,
            onTapMangaMenu: onTapMangaMenu,
            onTapFixSource: onTapFixSource,
          );
        },
      ),
    );
  }

  @override
  State<SearchMangaScreen> createState() => _SearchMangaScreenState();
}

class _SearchMangaScreenState extends State<SearchMangaScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  SearchMangaScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<SearchMangaScreenState> builder,
    BlocBuilderCondition<SearchMangaScreenState>? buildWhen,
  }) {
    return BlocBuilder<SearchMangaScreenCubit, SearchMangaScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _builder(
      buildWhen: (prev, curr) => prev.sources != curr.sources,
      builder: (context, state) {
        final theme = Theme.of(context);

        if (state.sources.isEmpty) {
          return ScaffoldScreen(
            appBar: AppBar(
              title: const Text('Search Manga'),
              centerTitle: false,
            ),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No sources enabled'),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: widget.onTapBrowseSources,
                    child: const Text('Open Source List'),
                  ),
                ],
              ),
            ),
          );
        }

        return DefaultTabController(
          // Hardening, not a crash fix (#221 review): the controller's
          // length already follows updates, so the mismatch does not
          // actually throw — but keying on the length documents that a
          // source-count change rebuilds the whole tab controller (result
          // tabs and their state included) instead of mutating one in
          // place.
          key: ValueKey(state.sources.length),
          length: state.sources.length,
          child: ScaffoldScreen(
            appBar: AppBar(
              centerTitle: false,
              title: Container(
                alignment: Alignment.centerLeft,
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  decoration: InputDecoration(
                    hintText: 'Search...',
                    filled: false,
                    border: InputBorder.none,
                    hintStyle: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  cursorColor: Colors.white,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                  ),
                  onSubmitted: (value) => _cubit(context)?.set(keyword: value),
                ),
              ),
              bottom: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  ...state.sources.map(
                    (source) => Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CachedNetworkImage(
                            imageUrl: source.iconUrl,
                            cacheManager: widget.imagesCacheManager,
                            height: 16,
                            width: 16,
                            errorWidget: (context, url, error) {
                              return ImageInfoWidget.error(
                                url: url,
                                error: error,
                              );
                            },
                            progressIndicatorBuilder: (context, url, progress) {
                              return ImageInfoWidget.loading(
                                url: url,
                                progress: progress.progress,
                              );
                            },
                          ),
                          const SizedBox(width: 8),
                          Text(
                            source.name,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                _builder(
                  buildWhen: (prev, curr) => prev.parameter != curr.parameter,
                  builder: (context, state) {
                    return IconButton(
                      onPressed: () async {
                        final result = await widget.onTapFilter?.call(
                          state.parameter,
                        );

                        if (context.mounted && result != null) {
                          _cubit(context)?.set(parameter: result);
                        }
                      },
                      icon: const Icon(Icons.filter_list),
                    );
                  },
                ),
              ],
            ),
            body: TabBarView(
              children: [
                ...state.sources.map(
                  (source) {
                    final cubit = _cubit(context);
                    if (cubit == null) return const SizedBox.shrink();
                    return widget.widgetBuilder(source, cubit);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
