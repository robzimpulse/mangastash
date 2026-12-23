import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';

import '../database/database.dart';
import '../extension/non_empty_string_list_extension.dart';
import '../tables/image_tables.dart';

part 'image_dao.g.dart';

@DriftAccessor(tables: [ImageTables])
class ImageDao extends DatabaseAccessor<AppDatabase> with _$ImageDaoMixin {
  ImageDao(super.db);

  SimpleSelectStatement<$ImageTablesTable, ImageDrift> get _selector {
    return select(imageTables)..orderBy([(o) => OrderingTerm.asc(o.order)]);
  }

  DeleteStatement<$ImageTablesTable, ImageDrift> get _deleter {
    return delete(imageTables);
  }

  Expression<bool> _filter({
    required $ImageTablesTable f,
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> chapterIds = const [],
  }) {
    return [
      f.id.isIn(ids.nonEmpty.distinct),
      f.webUrl.isIn(webUrls.nonEmpty.distinct),
      f.chapterId.isIn(chapterIds.nonEmpty.distinct),
    ].fold(const Constant(false), (a, b) => a | b);
  }

  @visibleForTesting
  Future<List<ImageDrift>> get all => _selector.get();

  Future<List<ImageDrift>> search({
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> chapterIds = const [],
  }) {
    final selector = _selector;
    selector.where(
      (f) => _filter(f: f, ids: ids, webUrls: webUrls, chapterIds: chapterIds),
    );
    return transaction(() => selector.get());
  }

  Future<List<ImageDrift>> remove({
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> chapterIds = const [],
  }) {
    final selector = _deleter;
    selector.where(
      (f) => _filter(f: f, ids: ids, webUrls: webUrls, chapterIds: chapterIds),
    );
    return transaction(() => selector.goAndReturn());
  }

  /// Removes the first of [rows] and returns it as a companion, or an empty
  /// companion when no row is left.
  ImageTablesCompanion _takeFirst(List<ImageDrift>? rows) {
    if (rows == null || rows.isEmpty) return const ImageTablesCompanion();
    return rows.removeAt(0).toCompanion(true);
  }

  /// Replaces the pages of [chapterId] with [values], in order.
  ///
  /// A page whose url was already stored keeps its row id; when a url repeats,
  /// each old id goes to at most one page, lowest `order` first. Empty [values]
  /// is a no-op. Usage: `await adds(chapterId, values: imageUrls)`.
  Future<List<ImageDrift>> adds(
    String chapterId, {
    List<String> values = const [],
  }) {
    if (values.isEmpty) return Future.value([]);

    return transaction(() async {
      final removed = await remove(chapterIds: [chapterId]);
      final existing = removed
          .sortedBy<num>((e) => e.order)
          .groupListsBy((e) => e.webUrl);

      final entries = [
        for (final (index, value) in values.indexed)
          _takeFirst(existing[value]).copyWith(
            chapterId: Value(chapterId),
            webUrl: Value(value),
            order: Value(index),
          ),
      ];
      await batch((b) => b.insertAll(imageTables, entries));

      return search(chapterIds: [chapterId]);
    });
  }
}
