// Tests for MangaSearchParamConfiguratorScreenCubit.reset: it restores the
// original filter, or clears the filter when the sheet opened without one
// (issue #268).
//
// Run with: fvm flutter test test/src/manga_search_param_configurator_screen/manga_search_param_configurator_screen_cubit_test.dart
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:ui_browse/src/manga_search_param_configurator_screen/manga_search_param_configurator_screen_cubit.dart';
import 'package:ui_browse/src/manga_search_param_configurator_screen/manga_search_param_configurator_screen_state.dart';

void main() {
  const modified = SearchMangaParameter(status: [MangaStatus.ongoing]);

  test('reset without an original clears the filter (#268)', () {
    final cubit = MangaSearchParamConfiguratorScreenCubit();
    addTearDown(cubit.close);
    cubit.update(modified: modified);

    cubit.reset();

    expect(cubit.state.modified, const SearchMangaParameter());
  });

  test('reset restores the original filter', () {
    const original = SearchMangaParameter(title: 'solo');
    final cubit = MangaSearchParamConfiguratorScreenCubit(
      initialState: const MangaSearchParamConfiguratorScreenState(
        original: original,
        modified: original,
      ),
    );
    addTearDown(cubit.close);
    cubit.update(modified: modified);

    cubit.reset();

    expect(cubit.state.modified, original);
  });
}
