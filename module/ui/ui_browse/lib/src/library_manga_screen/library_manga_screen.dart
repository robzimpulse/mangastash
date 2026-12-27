import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/foundation.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'library_manga_screen_cubit.dart';
import 'library_manga_screen_state.dart';

class LibraryMangaScreen extends StatefulWidget {
  const LibraryMangaScreen({
    super.key,
    required this.imagesCacheManager,
    this.onTapManga,
    this.onTapAddManga,
    this.onTapMangaMenu,
  });

  final ValueSetter<Manga?>? onTapManga;

  final AsyncValueGetter<String?>? onTapAddManga;

  final Future<MangaMenu?> Function(bool)? onTapMangaMenu;

  final ImagesCacheManager imagesCacheManager;

  static Widget create({
    required ServiceLocator locator,
    ValueSetter<Manga?>? onTapManga,
    AsyncValueGetter<String?>? onTapAddManga,
    Future<MangaMenu?> Function(bool)? onTapMangaMenu,
    String? sourceId,
  }) {
    return BlocProvider(
      create: (context) {
        return LibraryMangaScreenCubit(
          listenMangaFromLibraryUseCase: locator(),
          listenSourcesUseCase: locator(),
          prefetchMangaUseCase: locator(),
          listenPrefetchMangaUseCase: locator(),
          removeFromLibraryUseCase: locator(),
          prefetchChapterUseCase: locator(),
          downloadUseCase: locator(),
          getMangaFromUrlUseCase: locator(),
          addToLibraryUseCase: locator(),
          listenSettingDownloadedOnlyUseCase: locator(),
          listenDownloadedMangaUseCase: locator(),
        );
      },
      child: LibraryMangaScreen(
        imagesCacheManager: locator(),
        onTapManga: onTapManga,
        onTapAddManga: onTapAddManga,
        onTapMangaMenu: onTapMangaMenu,
      ),
    );
  }

  @override
  State<LibraryMangaScreen> createState() => _LibraryMangaScreenState();
}

class _LibraryMangaScreenState extends State<LibraryMangaScreen> {
  final _scrollController = ScrollController();

  final TextEditingController _searchController = TextEditingController();

  final FocusNode _searchFocusNode = FocusNode();

  /// Debounces the title filter: typing fires a burst of onChanged calls,
  /// and only the last one (after 300ms of silence) re-runs the filter
  /// (issue #131). Cancelled on submit and on search close so a pending
  /// keystroke cannot re-apply a stale filter afterwards.
  final _titleDebounce = Debounce();

  LibraryMangaScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<LibraryMangaScreenState> builder,
    BlocBuilderCondition<LibraryMangaScreenState>? buildWhen,
  }) {
    return BlocBuilder<LibraryMangaScreenCubit, LibraryMangaScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  BlocConsumer _consumer({
    required BlocWidgetBuilder<LibraryMangaScreenState> builder,
    BlocBuilderCondition<LibraryMangaScreenState>? buildWhen,
    required BlocWidgetListener<LibraryMangaScreenState> listener,
    BlocListenerCondition<LibraryMangaScreenState>? listenWhen,
  }) {
    return BlocConsumer<LibraryMangaScreenCubit, LibraryMangaScreenState>(
      buildWhen: buildWhen,
      builder: builder,
      listener: listener,
      listenWhen: listenWhen,
    );
  }

  @override
  void dispose() {
    _titleDebounce.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<LibraryMangaScreenCubit, LibraryMangaScreenState>(
          // A failed add-by-URL (invalid URL, unknown source, fetch error) is
          // transient feedback about an action, not a grid state — surface it
          // as a snackbar instead of leaving the user without any response
          // (#121).
          listenWhen: (prev, curr) => prev.addMangaError != curr.addMangaError,
          listener: (context, state) {
            final error = state.addMangaError;
            if (error == null) return;
            // Strip the "Exception: " noise from `toString()` so the snackbar
            // reads "Failed to add manga: Unsupported manga url: …".
            final message = error.toString().replaceFirst('Exception: ', '');
            context.showSnackBar(message: 'Failed to add manga: $message');
          },
        ),
        BlocListener<LibraryMangaScreenCubit, LibraryMangaScreenState>(
          listenWhen: (prev, curr) {
            return prev.libraryFailure != curr.libraryFailure;
          },
          listener: (context, state) {
            final failure = state.libraryFailure;
            if (failure == null) return;
            context.showSnackBar(message: failure.message);
          },
        ),
      ],
      child: ScaffoldScreen(
        appBar: AppBar(
          title: _title(context: context),
          actions: [
            _layoutSearch(context: context),
            _layoutAdd(context: context),
            _layoutRefresh(context: context),
          ],
        ),
        body: _content(context),
      ),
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
        _cubit(context)?.remove(manga: manga);
      case MangaMenu.prefetch:
        _cubit(context)?.prefetch(mangas: [manga]);
    }
  }

  Widget _title({required BuildContext context}) {
    return _consumer(
      listenWhen: (prev, curr) => prev.isSearchActive != curr.isSearchActive,
      listener: (context, state) {
        state.isSearchActive
            ? _searchFocusNode.requestFocus()
            : _searchFocusNode.unfocus();
      },
      buildWhen: (prev, curr) => prev.isSearchActive != curr.isSearchActive,
      builder: (context, state) {
        if (!state.isSearchActive) {
          return const Text('Library');
        }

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
            // Debounced (issue #131): submitting applies the filter
            // immediately and cancels the pending debounce.
            onChanged:
                (value) => _titleDebounce(
                  () => _cubit(context)?.update(mangaTitle: value),
                ),
            onSubmitted: (value) {
              _titleDebounce.cancel();
              _cubit(context)?.update(mangaTitle: value);
            },
          ),
        );
      },
    );
  }

  Widget _layoutRefresh({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) => prev.mangas != curr.mangas,
      builder: (context, state) {
        if (state.mangas.isEmpty) {
          return const SizedBox.shrink();
        }

        return IconButton(
          icon: const Icon(Icons.cloud_download),
          onPressed: () => _cubit(context)?.prefetch(mangas: state.mangas),
        );
      },
    );
  }

  Widget _layoutSearch({required BuildContext context}) {
    return _builder(
      buildWhen: (prev, curr) => prev.isSearchActive != curr.isSearchActive,
      builder: (context, state) {
        return IconButton(
          icon: Icon(state.isSearchActive ? Icons.close : Icons.search),
          onPressed: () {
            final next = !state.isSearchActive;
            // Keep the field in sync with the reset filter (issue #124);
            // clear() does not fire onChanged, so the cubit's own reset in
            // update() is what clears the state. A keystroke debounced just
            // before closing must not re-apply its stale filter afterwards
            // (issue #131).
            if (!next) {
              _titleDebounce.cancel();
              _searchController.clear();
            }
            _cubit(context)?.update(isSearchActive: next);
          },
        );
      },
    );
  }

  Widget _layoutAdd({required BuildContext context}) {
    return IconButton(
      icon: const Icon(Icons.add),
      onPressed: () async {
        final result = await widget.onTapAddManga?.call();
        if (!context.mounted || result == null) return;
        _cubit(context)?.add(url: result);
      },
    );
  }

  Widget _content(BuildContext context) {
    return _builder(
      buildWhen: (prev, curr) {
        return [
          prev.filteredMangas != curr.filteredMangas,
          prev.sources != curr.sources,
          prev.prefetchedMangaIds != curr.prefetchedMangaIds,
          prev.isDownloadedOnly != curr.isDownloadedOnly,
          prev.downloadedMangaIds != curr.downloadedMangaIds,
        ].contains(true);
      },
      builder: (context, state) {
        final grid = GridWidget(
          itemBuilder: (context, data) {
            return MangaItemWidget(
              manga: data,
              cacheManager: widget.imagesCacheManager,
              isPrefetching: state.prefetchedMangaIds.contains(data.id),
              onTap: () => widget.onTapManga?.call(data),
              onLongPress: () {
                _onTapMenu(context: context, manga: data, isOnLibrary: true);
              },
            );
          },
          error: state.error,
          isLoading: state.isLoading || state.isLoadingDownloads,
          hasNext: false,
          data: state.filteredMangas,
          emptyText: state.hasNoDownloads
              ? 'No downloaded titles\n'
                    'Turn off Downloaded Only in More to see all titles.'
              : 'Empty Data',
        );
        if (!state.isDownloadedOnly) return grid;

        return Column(
          children: [
            _downloadedOnlyLine(context: context),
            Expanded(child: grid),
          ],
        );
      },
    );
  }

  /// Says why titles are missing while Downloaded Only is on (#329).
  Widget _downloadedOnlyLine({required BuildContext context}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          const Icon(Icons.cloud_off, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Downloaded only',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
