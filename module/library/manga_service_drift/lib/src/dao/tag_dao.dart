import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';

import '../../manga_service_drift.dart';
import '../extension/companion_equality.dart';
import '../extension/non_empty_string_list_extension.dart';
import '../extension/nullable_generic.dart';
import '../tables/relationship_tables.dart';
import '../tables/tag_tables.dart';

part 'tag_dao.g.dart';

@DriftAccessor(tables: [TagTables, RelationshipTables])
class TagDao extends DatabaseAccessor<AppDatabase> with _$TagDaoMixin {
  TagDao(super.db);

  SimpleSelectStatement<$TagTablesTable, TagDrift> get _selector {
    return select(tagTables);
  }

  DeleteStatement<$TagTablesTable, TagDrift> get _deleter {
    return delete(tagTables);
  }

  Expression<bool> _filter({
    required $TagTablesTable f,
    List<int> ids = const [],
    List<String> tagIds = const [],
    List<String> names = const [],
    List<String> sources = const [],
  }) {
    return [
      f.id.isIn(ids.distinct),
      f.tagId.isIn(tagIds.nonEmpty.distinct),
      f.name.isIn(names.nonEmpty.distinct),
      f.source.isIn(sources.nonEmpty.distinct),
    ].fold(const Constant(false), (a, b) => a | b);
  }

  @visibleForTesting
  Future<List<TagDrift>> get all => _selector.get();

  Future<List<TagDrift>> search({
    List<int> ids = const [],
    List<String> tagIds = const [],
    List<String> names = const [],
    List<String> sources = const [],
  }) {
    final selector =
        _selector..where(
          (f) => _filter(
            f: f,
            ids: ids,
            tagIds: tagIds,
            names: names,
            sources: sources,
          ),
        );
    return transaction(() => selector.get());
  }

  Future<List<TagDrift>> remove({
    List<int> ids = const [],
    List<String> tagIds = const [],
    List<String> names = const [],
    List<String> sources = const [],
  }) {
    final selector =
        _deleter..where(
          (f) => _filter(
            f: f,
            ids: ids,
            tagIds: tagIds,
            names: names,
            sources: sources,
          ),
        );
    return transaction(() => selector.goAndReturn());
  }

  /// Inserts or updates [values], and returns one row for each entry.
  ///
  /// An entry matches a row of the same source by tag id, then by name. A
  /// matched row keeps its id, and is not written when nothing changes. Two
  /// matched rows become one, see [_merge].
  Future<List<TagDrift>> adds({required List<TagTablesCompanion> values}) {
    return transaction(() async {
      final stored = await search(
        tagIds: [...values.map((e) => e.tagId.valueOrNull).nonNulls],
        names: [...values.map((e) => e.name.valueOrNull).nonNulls],
      );
      final tags = {for (final e in stored) e.id: e};

      final data = <TagDrift>[];

      for (final (index, entry) in values.indexed) {
        final byTagId = entry.tagId.valueOrNull?.let(
          (id) => tags.values.firstWhereOrNull(
            (e) => e.tagId == id && e.source == entry.source.valueOrNull,
          ),
        );
        var byName = entry.name.valueOrNull?.let(
          (name) => tags.values.firstWhereOrNull(
            (e) => e.name == name && e.source == entry.source.valueOrNull,
          ),
        );

        if (byName != null && byName.id != byTagId?.id) {
          if (_isRenamed(byName, values.skip(index + 1))) {
            // Another genre, which gets its new name later in this list: free
            // the name until then.
            final parked = byName.copyWith(
              name: '${byName.name} #${byName.id}',
            );
            await update(tagTables).replace(parked);
            tags[parked.id] = parked;
            byName = null;
          } else if (byTagId != null) {
            // The source renamed the genre to a name that another row has:
            // both rows are this genre, and two rows cannot have the same
            // name (#363).
            await _merge(from: byName.id, into: byTagId.id);
            tags.remove(byName.id);
          }
        }

        final tag = (byTagId ?? byName);

        if (tag != null) {
          final incoming = entry.copyWith(id: Value(tag.id));
          if (!tag.toCompanion(true).shouldUpdate(incoming)) {
            data.add(tag);
            continue;
          }
        }

        // A matched row keeps its id: the upsert then conflicts on the
        // primary key and updates in place. Taking the entry's id would
        // insert a duplicate whenever source is NULL (NULLs never collide
        // on the per-source unique keys) and renumber a referenced id.
        final value = entry.copyWith(
          id: Value.absentIfNull(tag?.id ?? entry.id.valueOrNull),
          tagId: Value.absentIfNull(entry.tagId.valueOrNull ?? tag?.tagId),
          name: Value.absentIfNull(entry.name.valueOrNull ?? tag?.name),
        );

        final clause = into(tagTables);

        // DoUpdate, not insertOrReplace: REPLACE would delete the tag row
        // and cascade its relationship rows away across all manga (FK ON).
        // Empty target matches any uniqueness violation (id, tagId+name, …)
        // as an UPDATE.
        final result = await clause.insertReturning(
          value,
          onConflict: DoUpdate((_) => value, target: const []),
        );

        tags[result.id] = result;
        data.add(result);
      }

      return data;
    });
  }

  /// Whether [entries] give the genre of [tag] another name.
  bool _isRenamed(TagDrift tag, Iterable<TagTablesCompanion> entries) {
    return tag.tagId != null &&
        entries.any(
          (e) =>
              e.tagId.valueOrNull == tag.tagId &&
              e.source.valueOrNull == tag.source &&
              (e.name.valueOrNull ?? tag.name) != tag.name,
        );
  }

  /// Moves the manga links of the tag [from] to the tag [into] and deletes
  /// [from].
  ///
  /// A moved link keeps its row, so the genres of a manga keep their order. A
  /// link that [into] already has is skipped and goes with [from] (cascade).
  Future<void> _merge({required int from, required int into}) async {
    await customUpdate(
      'UPDATE OR IGNORE relationship_tables SET tag_id = ? WHERE tag_id = ?',
      variables: [Variable(into), Variable(from)],
      updates: {relationshipTables},
      updateKind: UpdateKind.update,
    );
    await (delete(tagTables)..where((f) => f.id.equals(from))).go();
  }

  Future<List<TagDrift>> reattach({
    required String mangaId,
    String? source,
    List<String> values = const [],
  }) async {
    if (values.isEmpty) return Future.value([]);

    return transaction(() async {
      await detach(mangaId: mangaId);

      final tags = await adds(
        values: [
          for (final name in values)
            TagTablesCompanion.insert(
              name: name,
              source: Value.absentIfNull(source),
            ),
        ],
      );

      for (final tag in tags) {
        await attach(mangaId: mangaId, tagId: tag.id);
      }

      return tags;
    });
  }

  Future<void> attach({required String mangaId, required int tagId}) {
    return transaction(() {
      final value = RelationshipTablesCompanion(
        mangaId: Value(mangaId),
        tagId: Value(tagId),
      );

      final clause = into(relationshipTables);

      // Upsert (never REPLACE): re-attaching a tag must not delete the
      // relationship row — REPLACE on a no-FK-parent conflict is harmless
      // here, but the uniform DoUpdate keeps every write FK-safe.
      return clause.insert(
        value,
        onConflict: DoUpdate((_) => value, target: const []),
      );
    });
  }

  Future<void> detach({required String mangaId, int? tagId}) async {
    final selector = delete(relationshipTables)..where(
      (f) => [
        f.mangaId.equals(mangaId),
        if (tagId != null) f.tagId.equals(tagId),
      ].reduce((a, b) => a & b),
    );

    return transaction(() => selector.go());
  }
}
