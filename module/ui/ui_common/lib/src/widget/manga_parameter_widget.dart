import 'package:collection/collection.dart';
import 'package:core_environment/core_environment.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/material.dart';
import 'package:intersperse/intersperse.dart';

import 'base/checkbox_with_text_widget.dart';

/// The sections of a manga search filter for [parameter]; every change is
/// reported through [onChanged]. Pass the [filters] of a source to show only
/// what it supports. Values that the source cannot use stay in [parameter] and
/// show as not chosen.
class MangaParameterWidget extends StatelessWidget {
  const MangaParameterWidget({
    super.key,
    required this.parameter,
    this.availableTags = const {},
    this.filters,
    this.onChanged,
  });

  final SearchMangaParameter parameter;

  final Set<Tag> availableTags;

  /// Filters of the source; null: every option is shown.
  final SourceFilters? filters;

  final ValueSetter<SearchMangaParameter>? onChanged;

  List<String> get includedTags => [...?parameter.includedTags];

  List<String> get excludedTags => [...?parameter.excludedTags];

  Widget _buildOrders(BuildContext context) {
    final orders = filters?.orders;
    final current = parameter.orders?.entries.firstOrNull;
    final active =
        orders == null || orders.contains(current?.key) ? current : null;
    final showDirection = filters?.bothDirections ?? true;

    return ExpansionTile(
      title: const Text('Order'),
      subtitle:
          active != null
              ? Text(
                showDirection
                    ? '${active.key.label}: ${active.value.label}'
                    : active.key.label,
                style: Theme.of(context).textTheme.labelMedium,
              )
              : null,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          child: Row(
            children: [
              Text('By: ', maxLines: 1, overflow: TextOverflow.ellipsis),
              SizedBox(width: 8),
              Flexible(
                child: DropdownButton<SearchOrders>(
                  isExpanded: true,
                  value: active?.key,
                  items: [
                    ...SearchOrders.values
                        .where((e) => orders?.contains(e) ?? true)
                        .map(
                          (e) => DropdownMenuItem(
                            value: e,
                            child: Text(
                              e.label,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    onChanged?.call(
                      parameter.copyWith(
                        orders: {
                          value: current?.value ?? OrderDirections.ascending,
                        },
                      ),
                    );
                  },
                ),
              ),
              if (showDirection) ...[
                SizedBox(width: 8),
                Flexible(
                  child: DropdownButton<OrderDirections>(
                    isExpanded: true,
                    value: active?.value,
                    items: [
                      ...OrderDirections.values.map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(
                            e.label,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      onChanged?.call(
                        parameter.copyWith(
                          orders: {
                            active?.key ??
                                orders?.first ??
                                SearchOrders.relevance: value,
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatus(BuildContext context) {
    final supported = filters?.status;
    // A source with filters takes one status: the first one that it supports.
    final chosen =
        supported == null
            ? parameter.status
            : [...?parameter.status?.where(supported.contains).take(1)];
    final active = chosen?.labels;
    return ExpansionTile(
      title: const Text('Status'),
      subtitle:
          active != null && active.isNotEmpty
              ? Text(active, style: Theme.of(context).textTheme.labelMedium)
              : null,
      children: [
        ...MangaStatus.values
            .where((key) => supported?.contains(key) ?? true)
            .map(
              (key) => CheckboxListTile(
                title: Text(key.label),
                value: chosen?.contains(key) == true,
                onChanged: (value) {
                  if (value == null) return;
                  final values = [if (supported == null) ...?parameter.status];
                  value ? values.add(key) : values.remove(key);
                  onChanged?.call(parameter.copyWith(status: values));
                },
              ),
            ),
      ],
    );
  }

  Widget _buildContentRating(BuildContext context) {
    final active = parameter.contentRating?.labels;
    return ExpansionTile(
      title: const Text('Content Rating'),
      subtitle:
          active != null && active.isNotEmpty
              ? Text(active, style: Theme.of(context).textTheme.labelMedium)
              : null,
      children: [
        ...ContentRating.values.map(
          (key) => CheckboxListTile(
            title: Text(key.label),
            value: parameter.contentRating?.contains(key) == true,
            onChanged: (value) {
              if (value == null) return;
              final values = [...?parameter.contentRating];
              value ? values.add(key) : values.remove(key);
              onChanged?.call(parameter.copyWith(contentRating: values));
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOriginalLanguage(BuildContext context) {
    final included = parameter.originalLanguage?.labels;
    final excluded = parameter.excludedOriginalLanguages?.labels;

    final shouldHideSubtitle = [
      included == null || included.isEmpty,
      excluded == null || excluded.isEmpty,
    ].every((e) => e);

    return ExpansionTile(
      title: const Text('Original Language'),
      subtitle:
          shouldHideSubtitle
              ? null
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (included != null && included.isNotEmpty)
                    Text(
                      'Included: $included',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  if (excluded != null && excluded.isNotEmpty)
                    Text(
                      'Excluded: $excluded',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                ],
              ),
      children: [
        ...LanguageCodes.values.map((key) {
          final included = parameter.originalLanguage;
          final excluded = parameter.excludedOriginalLanguages;

          return CheckboxListTile(
            title: Text(key.label),
            tristate: true,
            value:
                (included?.contains(key) ?? false)
                    ? true
                    : (excluded?.contains(key) ?? false)
                    ? null
                    : false,
            onChanged: (value) {
              final originalLanguage =
                  (value == true)
                      ? ([...?included, key])
                      : ([...?included]..remove(key));

              final excludedOriginalLanguages =
                  (value == null)
                      ? ([...?excluded, key])
                      : ([...?excluded]..remove(key));

              onChanged?.call(
                parameter.copyWith(
                  originalLanguage: originalLanguage,
                  excludedOriginalLanguages: excludedOriginalLanguages,
                ),
              );
            },
          );
        }),
      ],
    );
  }

  Widget _buildAvailableTranslatedLanguage(BuildContext context) {
    final active = parameter.availableTranslatedLanguage?.labels;
    return ExpansionTile(
      title: const Text('Available Translated Language'),
      subtitle:
          active != null && active.isNotEmpty
              ? Text(active, style: Theme.of(context).textTheme.labelMedium)
              : null,
      children: [
        ...LanguageCodes.values.map((key) {
          final param = parameter.availableTranslatedLanguage;
          return CheckboxListTile(
            title: Text(key.label),
            value: param?.contains(key) == true,
            onChanged: (value) {
              if (value == null) return;
              final values = [...?param];
              value ? values.add(key) : values.remove(key);
              onChanged?.call(
                parameter.copyWith(availableTranslatedLanguage: values),
              );
            },
          );
        }),
      ],
    );
  }

  Widget _buildPublicationDemographic(BuildContext context) {
    final active = parameter.publicationDemographic?.labels;
    return ExpansionTile(
      title: const Text('Publication Demographic'),
      subtitle:
          active != null && active.isNotEmpty
              ? Text(active, style: Theme.of(context).textTheme.labelMedium)
              : null,
      children: [
        ...PublicDemographic.values.map((key) {
          final param = parameter.publicationDemographic;
          return CheckboxListTile(
            title: Text(key.label),
            value: param?.contains(key) == true,
            onChanged: (value) {
              if (value == null) return;
              final values = [...?param];
              value ? values.add(key) : values.remove(key);
              onChanged?.call(
                parameter.copyWith(publicationDemographic: values),
              );
            },
          );
        }),
      ],
    );
  }

  Widget _buildTags(BuildContext context) {
    final isOne = filters?.genres == SourceGenreChoice.one;
    final canExclude = filters?.excludeGenres ?? true;
    final hasModes = filters?.genreModes ?? true;
    // What the source uses: with one genre it takes the first one only.
    final shownIncluded = [...includedTags.take(isOne ? 1 : includedTags.length)];
    final shownExcluded = [if (canExclude) ...excludedTags];

    final inc = shownIncluded
        .map((e) => availableTags.firstWhereOrNull((tag) => tag.id == e)?.name)
        .nonNulls
        .where((e) => e.isNotEmpty)
        .map(
          (e) => TextSpan(
            text: e,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
        )
        .intersperse(
          TextSpan(
            text: hasModes ? ' ${parameter.includedTagsMode.label} ' : ', ',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        );

    final exc = shownExcluded
        .map((e) => availableTags.firstWhereOrNull((tag) => tag.id == e)?.name)
        .nonNulls
        .where((e) => e.isNotEmpty)
        .map(
          (e) => TextSpan(
            text: e,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
        )
        .intersperse(
          TextSpan(
            // Only MangaDex (no filters) lets the user choose this mode.
            text:
                filters == null
                    ? ' ${parameter.excludedTagsMode.label} '
                    : ', ',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        );

    final shouldHideSubtitle = [
      inc.isEmpty,
      exc.isEmpty,
    ].every((e) => e);

    return ExpansionTile(
      title: const Text('Tags'),
      subtitle:
          shouldHideSubtitle
              ? null
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (inc.isNotEmpty)
                    RichText(
                      text: TextSpan(
                        text: 'Included: ',
                        children: [...inc],
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  if (exc.isNotEmpty)
                    RichText(
                      text: TextSpan(
                        text: 'Excluded: ',
                        children: [...exc],
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                ],
              ),
      children: [
        if (hasModes)
          SwitchListTile(
            title: const Text('Included Tags Mode'),
            subtitle: Text(parameter.includedTagsMode.label),
            value: parameter.includedTagsMode == TagsMode.or,
            onChanged: (value) {
              return onChanged?.call(
                parameter.copyWith(
                  includedTagsMode: value ? TagsMode.or : TagsMode.and,
                ),
              );
            },
          ),
        if (filters == null)
          SwitchListTile(
            title: const Text('Excluded Tags Mode'),
            subtitle: Text(parameter.excludedTagsMode.label),
            value: parameter.excludedTagsMode == TagsMode.or,
            onChanged: (value) {
              return onChanged?.call(
                parameter.copyWith(
                  excludedTagsMode: value ? TagsMode.or : TagsMode.and,
                ),
              );
            },
          ),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {0: FlexColumnWidth(), 1: FlexColumnWidth()},
          children: [
            for (final pair in availableTags.slices(2))
              TableRow(
                children: [
                  for (final (index, tag) in pair.indexed) ...[
                    TableCell(
                      child: CheckboxWithTextWidget(
                        tristate: canExclude,
                        reversed: index.isEven,
                        value:
                            shownIncluded.contains(tag.id)
                                ? true
                                : shownExcluded.contains(tag.id)
                                ? null
                                : false,
                        onChanged: (value) {
                          final include = [...includedTags];
                          final exclude = [...excludedTags];

                          tag.id?.let((id) {
                            // With one genre, a new choice replaces the old
                            // one, and unchecking it drops the hidden rest.
                            if (isOne &&
                                (value == true ||
                                    shownIncluded.contains(id))) {
                              include.clear();
                            }
                            if (value == true) {
                              include.add(id);
                              exclude.remove(id);
                            } else if (value == false) {
                              include.remove(id);
                              exclude.remove(id);
                            } else {
                              include.remove(id);
                              exclude.add(id);
                            }
                          });

                          onChanged?.call(
                            parameter.copyWith(
                              includedTags: include,
                              excludedTags: exclude,
                            ),
                          );
                        },
                        text: Expanded(
                          child: Text(
                            tag.name ?? '',
                            textAlign:
                                index.isEven ? TextAlign.end : TextAlign.start,
                          ),
                        ),
                      ),
                    ),
                    if (pair.length < 2) const TableCell(child: SizedBox()),
                  ],
                ],
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final filters = this.filters;

    if (filters != null &&
        !filters.withTitle &&
        parameter.title?.isNotEmpty == true) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('This source cannot filter a title search.'),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (filters == null || filters.orders.isNotEmpty) _buildOrders(context),
        if (filters == null || filters.status.isNotEmpty) _buildStatus(context),
        if (filters == null) ...[
          _buildContentRating(context),
          _buildOriginalLanguage(context),
          _buildAvailableTranslatedLanguage(context),
          _buildPublicationDemographic(context),
        ],
        if ((filters == null || filters.genres != null) &&
            availableTags.isNotEmpty)
          _buildTags(context),
      ],
    );
  }
}
