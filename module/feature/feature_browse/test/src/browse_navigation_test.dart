// Widget tests for the BrowseNavigation helpers: each one opens its route with
// the right parameters, and a missing id shows a snackbar instead of an
// assertion from go_router (issue #268).
//
// Usage: run from `module/feature/feature_browse` with `fvm flutter test`.
import 'package:core_route/core_route.dart';
import 'package:feature_browse/feature_browse.dart';
import 'package:feature_common/feature_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BuildContext home;

  /// Pumps a home page and one page per browse route that prints its location.
  Future<void> pumpApp(WidgetTester tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(
              builder: (context) {
                home = context;
                return const Text('home');
              },
            ),
          ),
        ),
        for (final path in [
          BrowseRoutePath.browseManga,
          BrowseRoutePath.mangaDetail,
          BrowseRoutePath.chapterDetail,
        ])
          GoRoute(
            path: path,
            name: path,
            builder: (context, state) => Scaffold(
              body: Text(
                '${state.name} ${state.pathParameters} '
                '${state.uri.queryParameters}',
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  }

  final opens = <String, (Future<Object?> Function(BuildContext), String)>{
    'pushMangaDetail': (
      (context) => context.pushMangaDetail(source: 'Manga Dex', mangaId: 'm/1'),
      '${BrowseRoutePath.mangaDetail} {source: Manga Dex, mangaId: m/1} {}',
    ),
    'pushChapterDetail': (
      (context) => context.pushChapterDetail(
        source: 'Manga Dex',
        mangaId: 'm-1',
        chapterId: 'c-1',
      ),
      '${BrowseRoutePath.chapterDetail} '
          '{source: Manga Dex, mangaId: m-1, chapterId: c-1} {}',
    ),
    'pushBrowseManga': (
      (context) => context.pushBrowseManga(source: 'Manga Dex', tagId: 't-1'),
      '${BrowseRoutePath.browseManga} {source: Manga Dex} {tagId: t-1}',
    ),
    'pushBrowseManga without a tag': (
      (context) => context.pushBrowseManga(source: 'Manga Dex'),
      '${BrowseRoutePath.browseManga} {source: Manga Dex} {}',
    ),
  };

  for (final MapEntry(key: name, value: (push, location)) in opens.entries) {
    testWidgets('$name opens its route', (tester) async {
      await pumpApp(tester);

      push(home);
      await tester.pumpAndSettle();

      expect(find.text(location), findsOneWidget);
    });
  }

  for (final missing in [null, '']) {
    final label = missing == null ? 'a null' : 'an empty';
    final rejected = <String, Future<Object?> Function(BuildContext)>{
      'pushMangaDetail, source': (context) {
        return context.pushMangaDetail(source: missing, mangaId: 'm-1');
      },
      'pushMangaDetail, mangaId': (context) {
        return context.pushMangaDetail(source: 'Manga Dex', mangaId: missing);
      },
      'pushChapterDetail, chapterId': (context) {
        return context.pushChapterDetail(
          source: 'Manga Dex',
          mangaId: 'm-1',
          chapterId: missing,
        );
      },
      'pushBrowseManga, source': (context) {
        return context.pushBrowseManga(source: missing, tagId: 't-1');
      },
    };

    for (final MapEntry(key: name, value: push) in rejected.entries) {
      testWidgets('$label value shows the snackbar: $name', (tester) async {
        await pumpApp(tester);

        expect(await push(home), isNull);
        await tester.pumpAndSettle();

        expect(find.text('This item cannot be opened'), findsOneWidget);
        expect(find.text('home'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
