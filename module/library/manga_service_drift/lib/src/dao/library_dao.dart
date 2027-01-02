import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import '../database/database.dart';
import '../model/chapter_count_model.dart';
import '../model/manga_model.dart';
import '../tables/chapter_tables.dart';
import '../tables/library_tables.dart';
import '../tables/manga_tables.dart';
import '../tables/relationship_tables.dart';
import '../tables/tag_tables.dart';

part 'library_dao.g.dart';

@DriftAccessor(
  tables: [
    MangaTables,
    TagTables,
    RelationshipTables,
    LibraryTables,
    ChapterTables,
  ],
)
class LibraryDao extends DatabaseAccessor<AppDatabase> with _$LibraryDaoMixin {
  LibraryDao(super.db);

  JoinedSelectStatement<HasResultSet, dynamic> get _aggregate {
    return select(libraryTables).join([
      innerJoin(mangaTables, mangaTables.id.equalsExp(libraryTables.mangaId)),
      leftOuterJoin(
        relationshipTables,
        relationshipTables.mangaId.equalsExp(libraryTables.mangaId),
      ),
      leftOuterJoin(
        tagTables,
        tagTables.id.equalsExp(relationshipTables.tagId),
      ),
    ])..orderBy([OrderingTerm.asc(mangaTables.title)]);
  }

  List<MangaModel> _parse(List<TypedResult> rows) {
    final groups = rows.groupListsBy((e) => e.readTableOrNull(mangaTables));
    return [
      for (final key in groups.keys.nonNulls)
        MangaModel(
          manga: key,
          tags: [
            ...?groups[key]?.map((e) => e.readTableOrNull(tagTables)).nonNulls,
          ],
        ),
    ];
  }

  Stream<List<MangaModel>> get stream => _aggregate.watch().map(_parse);

  /// Read and total chapters of each library title, updated on every change.
  ///
  /// Languages and groups of one chapter number count once; a chapter without
  /// a number, or with a blank one (#376), counts on its own.
  Stream<List<ChapterCountModel>> get chapterCounts {
    final key = coalesce([
      FunctionCallExpression<String>('NULLIF', [
        chapterTables.chapter.trim(),
        const Constant(''),
      ]),
      chapterTables.id,
    ]);
    final total = key.count(distinct: true);
    final read = key.count(
      distinct: true,
      filter: chapterTables.lastReadAt.isNotNull(),
    );
    final selector =
        selectOnly(libraryTables).join([
            leftOuterJoin(
              chapterTables,
              chapterTables.mangaId.equalsExp(libraryTables.mangaId),
              useColumns: false,
            ),
          ])
          ..addColumns([libraryTables.mangaId, read, total])
          ..groupBy([libraryTables.mangaId]);

    return selector
        .map(
          (row) => ChapterCountModel(
            mangaId: row.read(libraryTables.mangaId)!,
            read: row.read(read) ?? 0,
            total: row.read(total) ?? 0,
          ),
        )
        .watch();
  }

  /// Library titles whose chapters were last checked at [before] or earlier,
  /// longest ago first. The check time is `updated_at`; a new title starts
  /// with the time when it was added (issue #299). A check time after [now]
  /// comes from a wrong device clock, so that title is due too.
  Future<List<MangaDrift>> dueForCheck({
    required DateTime before,
    required DateTime now,
  }) {
    final selector =
        select(libraryTables).join([
            innerJoin(
              mangaTables,
              mangaTables.id.equalsExp(libraryTables.mangaId),
            ),
          ])
          ..where(
            libraryTables.updatedAt.isSmallerOrEqualValue(before) |
                libraryTables.updatedAt.isBiggerThanValue(now),
          )
          ..orderBy([OrderingTerm.asc(libraryTables.updatedAt)]);
    return selector.map((row) => row.readTable(mangaTables)).get();
  }

  /// Records a successful chapter check [at] that time. Does nothing for a
  /// title that is not in the library.
  Future<void> markChecked({required String mangaId, required DateTime at}) {
    final s = update(libraryTables)..where((f) => f.mangaId.equals(mangaId));
    return transaction(
      () => s.write(LibraryTablesCompanion(updatedAt: Value(at))),
    );
  }

  /// Adds a manga to the library. Does nothing when it is already there.
  Future<void> add(String mangaId) {
    final data = LibraryTablesCompanion.insert(mangaId: mangaId);
    return transaction(
      () => into(libraryTables).insert(data, mode: InsertMode.insertOrIgnore),
    );
  }

  Future<void> remove(String mangaId) {
    final s = delete(libraryTables)..where((f) => f.mangaId.equals(mangaId));
    return transaction(() => s.go());
  }
}
