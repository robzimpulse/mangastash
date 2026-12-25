// Widget tests for MangaParameterWidget: without filters it shows every
// section; with the filters of a source (issue #325) it shows only what the
// source supports and ignores values the source cannot use.
//
// Run with: fvm flutter test test/src/widget/manga_parameter_widget_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_common/src/widget/base/checkbox_with_text_widget.dart';
import 'package:ui_common/ui_common.dart';

final _tags = {const Tag(id: 'a', name: 'Action'), const Tag(id: 'b', name: 'Drama')};

const _sections = [
  'Order',
  'Status',
  'Content Rating',
  'Original Language',
  'Available Translated Language',
  'Publication Demographic',
  'Tags',
];

const _note = 'This source cannot filter a title search.';

void main() {
  late SearchMangaParameter parameter;

  /// Pumps the widget; every change is stored in [parameter] and rebuilds it.
  Future<void> pumpWidget(
    WidgetTester tester, {
    SearchMangaParameter initial = const SearchMangaParameter(),
    SourceFilters? filters,
  }) {
    parameter = initial;
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder:
                  (context, setState) => MangaParameterWidget(
                    parameter: parameter,
                    availableTags: _tags,
                    filters: filters,
                    onChanged: (value) => setState(() => parameter = value),
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder tagCheckbox(String name) => find.descendant(
    of: find.widgetWithText(CheckboxWithTextWidget, name),
    matching: find.byType(Checkbox),
  );

  bool? tagValue(WidgetTester tester, String name) =>
      tester.widget<Checkbox>(tagCheckbox(name)).value;

  testWidgets('without filters all sections are shown', (tester) async {
    await pumpWidget(tester);

    for (final title in _sections) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('without filters all options of a section are shown', (
    tester,
  ) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(status: [MangaStatus.ongoing]),
    );
    await tap(tester, find.text('Order'));
    await tap(tester, find.text('Status'));
    await tap(tester, find.text('Tags'));

    expect(find.byType(DropdownButton<OrderDirections>), findsOneWidget);
    expect(find.text('Included Tags Mode'), findsOneWidget);
    expect(find.text('Excluded Tags Mode'), findsOneWidget);
    await tap(
      tester,
      find.widgetWithText(CheckboxListTile, MangaStatus.completed.label),
    );
    expect(parameter.status, [MangaStatus.ongoing, MangaStatus.completed]);
  });

  testWidgets('the summary shows the direction only when the source reads '
      'it', (tester) async {
    const initial = SearchMangaParameter(
      orders: {SearchOrders.title: OrderDirections.descending},
    );
    final title = SearchOrders.title.label;
    final direction = OrderDirections.descending.label;

    await pumpWidget(
      tester,
      initial: initial,
      filters: const SourceFilters(orders: {SearchOrders.title}),
    );
    expect(find.text(title), findsOneWidget);
    expect(find.textContaining(direction), findsNothing);
    expect(
      find.textContaining(OrderDirections.ascending.label),
      findsNothing,
    );

    await pumpWidget(
      tester,
      initial: initial,
      filters: const SourceFilters(
        orders: {SearchOrders.title},
        bothDirections: true,
      ),
    );
    expect(find.text('$title: $direction'), findsOneWidget);
  });

  testWidgets('only supported sections are shown', (tester) async {
    await pumpWidget(
      tester,
      filters: const SourceFilters(
        orders: {SearchOrders.title},
        genres: SourceGenreChoice.one,
      ),
    );

    for (final title in _sections) {
      expect(
        find.text(title),
        ['Order', 'Tags'].contains(title) ? findsOneWidget : findsNothing,
        reason: title,
      );
    }
  });

  testWidgets('an unsupported sort shows as empty', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(
        orders: {SearchOrders.relevance: OrderDirections.descending},
      ),
      filters: const SourceFilters(orders: {SearchOrders.title}),
    );
    expect(
      find.textContaining('${SearchOrders.relevance.label}:'),
      findsNothing,
    );

    await tap(tester, find.text('Order'));
    final dropdown = find.byType(DropdownButton<SearchOrders>);
    expect(tester.widget<DropdownButton<SearchOrders>>(dropdown).value, isNull);
    expect(tester.takeException(), isNull);

    await tap(tester, dropdown);
    expect(find.text(SearchOrders.rating.label), findsNothing);
    await tap(tester, find.text(SearchOrders.title.label).last);

    expect(parameter.orders, {SearchOrders.title: OrderDirections.descending});
  });

  testWidgets('the direction is hidden without bothDirections', (tester) async {
    await pumpWidget(
      tester,
      filters: const SourceFilters(orders: {SearchOrders.title}),
    );

    await tap(tester, find.text('Order'));

    expect(find.byType(DropdownButton<OrderDirections>), findsNothing);
  });

  testWidgets('the direction uses the first sort when none is supported', (
    tester,
  ) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(
        orders: {SearchOrders.updatedAt: OrderDirections.descending},
      ),
      filters: const SourceFilters(
        orders: {SearchOrders.title, SearchOrders.rating},
        bothDirections: true,
      ),
    );

    await tap(tester, find.text('Order'));
    final dropdown = find.byType(DropdownButton<OrderDirections>);
    expect(
      tester.widget<DropdownButton<OrderDirections>>(dropdown).value,
      isNull,
    );
    await tap(tester, dropdown);
    await tap(tester, find.text(OrderDirections.ascending.label).last);

    expect(parameter.orders, {SearchOrders.title: OrderDirections.ascending});
  });

  testWidgets('a new status replaces the old one', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(status: [MangaStatus.ongoing]),
      filters: const SourceFilters(
        status: {MangaStatus.ongoing, MangaStatus.completed},
      ),
    );
    await tap(tester, find.text('Status'));
    expect(find.text(MangaStatus.hiatus.label), findsNothing);
    final completed = find.widgetWithText(
      CheckboxListTile,
      MangaStatus.completed.label,
    );

    await tap(tester, completed);
    expect(parameter.status, [MangaStatus.completed]);

    await tap(tester, completed);
    expect(parameter.status, isEmpty);
  });

  testWidgets('an unsupported status is replaced too', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(status: [MangaStatus.hiatus]),
      filters: const SourceFilters(status: {MangaStatus.completed}),
    );
    await tap(tester, find.text('Status'));
    expect(find.text(MangaStatus.hiatus.label), findsNothing);

    await tap(
      tester,
      find.widgetWithText(CheckboxListTile, MangaStatus.completed.label),
    );

    expect(parameter.status, [MangaStatus.completed]);
  });

  testWidgets('a new genre replaces the old one', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(includedTags: ['other', 'a']),
      filters: const SourceFilters(genres: SourceGenreChoice.one),
    );
    await tap(tester, find.text('Tags'));
    // The source takes the first genre only, so no other one looks chosen.
    expect(tagValue(tester, 'Action'), isFalse);

    await tap(tester, tagCheckbox('Drama'));
    expect(parameter.includedTags, ['b']);

    await tap(tester, tagCheckbox('Drama'));
    expect(parameter.includedTags, isEmpty);
  });

  testWidgets('genres add up', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(includedTags: ['a']),
      filters: const SourceFilters(genres: SourceGenreChoice.many),
    );
    await tap(tester, find.text('Tags'));

    await tap(tester, tagCheckbox('Drama'));

    expect(parameter.includedTags, ['a', 'b']);
  });

  testWidgets('a genre excluded elsewhere is unchecked without '
      'excludeGenres', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(excludedTags: ['a']),
      filters: const SourceFilters(genres: SourceGenreChoice.many),
    );
    expect(find.textContaining('Excluded:', findRichText: true), findsNothing);
    await tap(tester, find.text('Tags'));
    expect(tagValue(tester, 'Action'), isFalse);
    expect(tester.takeException(), isNull);

    await tap(tester, tagCheckbox('Action'));

    expect(parameter.includedTags, ['a']);
    expect(parameter.excludedTags, isEmpty);
  });

  testWidgets('a genre can be excluded with excludeGenres', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(includedTags: ['a']),
      filters: const SourceFilters(
        genres: SourceGenreChoice.many,
        excludeGenres: true,
      ),
    );
    await tap(tester, find.text('Tags'));

    await tap(tester, tagCheckbox('Action'));

    expect(tagValue(tester, 'Action'), isNull);
    expect(parameter.excludedTags, ['a']);
    expect(parameter.includedTags, isEmpty);
  });

  testWidgets('unchecking an excluded genre keeps the one genre', (
    tester,
  ) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(
        includedTags: ['a'],
        excludedTags: ['b'],
      ),
      filters: const SourceFilters(
        genres: SourceGenreChoice.one,
        excludeGenres: true,
      ),
    );
    await tap(tester, find.text('Tags'));

    await tap(tester, tagCheckbox('Drama'));

    expect(parameter.includedTags, ['a']);
    expect(parameter.excludedTags, isEmpty);
  });

  testWidgets('modes are shown only with genreModes', (tester) async {
    await pumpWidget(
      tester,
      filters: const SourceFilters(
        genres: SourceGenreChoice.many,
        genreModes: true,
      ),
    );
    await tap(tester, find.text('Tags'));

    expect(find.text('Included Tags Mode'), findsOneWidget);
    expect(find.text('Excluded Tags Mode'), findsNothing);
  });

  testWidgets('no mode is shown without genreModes', (tester) async {
    await pumpWidget(
      tester,
      initial: const SearchMangaParameter(includedTags: ['a', 'b']),
      filters: const SourceFilters(genres: SourceGenreChoice.many),
    );
    // The summary does not claim a mode that the user cannot choose.
    expect(
      find.text('Included: Action, Drama', findRichText: true),
      findsOneWidget,
    );
    await tap(tester, find.text('Tags'));

    expect(find.text('Included Tags Mode'), findsNothing);
    expect(find.text('Excluded Tags Mode'), findsNothing);
  });

  group('title search', () {
    const titled = SearchMangaParameter(title: 'solo');
    const orders = {SearchOrders.title};

    testWidgets('shows only the note without withTitle', (tester) async {
      await pumpWidget(
        tester,
        initial: titled,
        filters: const SourceFilters(
          orders: orders,
          genres: SourceGenreChoice.many,
        ),
      );

      expect(find.text(_note), findsOneWidget);
      for (final title in _sections) {
        expect(find.text(title), findsNothing, reason: title);
      }
    });

    testWidgets('shows the sections with withTitle', (tester) async {
      await pumpWidget(
        tester,
        initial: titled,
        filters: const SourceFilters(orders: orders, withTitle: true),
      );

      expect(find.text(_note), findsNothing);
      expect(find.text('Order'), findsOneWidget);
    });

    testWidgets('an empty title shows the sections', (tester) async {
      await pumpWidget(
        tester,
        initial: const SearchMangaParameter(title: ''),
        filters: const SourceFilters(orders: orders),
      );

      expect(find.text(_note), findsNothing);
      expect(find.text('Order'), findsOneWidget);
    });
  });
}
