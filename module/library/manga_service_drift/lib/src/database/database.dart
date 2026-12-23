// The app's Drift database (schema v9): declares every table and DAO, the
// stepByStep migrations, and backup/restore/clear helpers.
//
// Usage: construct with an `Executor`; after changing a table, DAO or
// `schemaVersion`, run build_runner and `drift_dev make-migrations` (see
// CLAUDE.md "Adding a Drift Schema Version") and hand-write the new
// `fromNToN+1` step below. v7 (issue #115) adds `SourceScriptTables`, v8
// (issue #218) and v9 (issue #258) relax the chapter and image unique keys.
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:file/file.dart';
import 'package:uuid/uuid.dart';

import '../dao/chapter_dao.dart';
import '../dao/file_dao.dart';
import '../dao/history_dao.dart';
import '../dao/image_dao.dart';
import '../dao/job_dao.dart';
import '../dao/library_dao.dart';
import '../dao/manga_dao.dart';
import '../dao/source_script_dao.dart';
import '../dao/tag_dao.dart';
import '../tables/chapter_tables.dart';
import '../tables/file_tables.dart';
import '../tables/image_tables.dart';
import '../tables/job_tables.dart';
import '../tables/library_tables.dart';
import '../tables/manga_tables.dart';
import '../tables/relationship_tables.dart';
import '../tables/source_script_tables.dart';
import '../tables/tag_tables.dart';
import '../util/job_type_enum.dart';
import '../util/source_script_origin.dart';
import 'adapter/backup_database/backup_database_adapter.dart'
    if (dart.library.js_interop) 'adapter/backup_database/backup_database_web.dart'
    if (dart.library.io) 'adapter/backup_database/backup_database_io.dart';
import 'adapter/restore_database/restore_database_adapter.dart'
    if (dart.library.js_interop) 'adapter/restore_database/restore_database_web.dart'
    if (dart.library.io) 'adapter/restore_database/restore_database_io.dart';
import 'database.steps.dart';
import 'executor.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    ImageTables,
    ChapterTables,
    LibraryTables,
    MangaTables,
    TagTables,
    RelationshipTables,
    JobTables,
    FileTables,
    SourceScriptTables,
  ],
  daos: [
    MangaDao,
    ChapterDao,
    LibraryDao,
    JobDao,
    ImageDao,
    TagDao,
    HistoryDao,
    FileDao,
    SourceScriptDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  final Executor _executor;

  // After generating code, this class needs to define a `schemaVersion` getter
  // and a constructor telling drift where the database should be stored.
  // These are described in the getting started guide: https://drift.simonbinder.eu/setup/
  AppDatabase({required Executor executor})
    : _executor = executor,
      super(executor.build());

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      beforeOpen: (details) async {
        // FK enforcement is per-connection in SQLite (off by default).
        // Both the IO and web executors go through this hook.
        await customStatement('PRAGMA foreign_keys = ON');
      },
      onUpgrade: stepByStep(
        from1To2: (m, schema) async {
          // Historical: `path` was added in v2 and dropped again in v4, so
          // this step still has to create it for real v1 installs (from3To4
          // removes it again). The column is gone from the Dart table, so
          // `m.addColumn` — which needs the live definition — cannot be used.
          await customStatement(
            'ALTER TABLE job_tables ADD COLUMN path TEXT NULL',
          );
        },
        from2To3: (m, schema) async {
          // Legacy installs may hold rows whose parent was deleted before
          // #136's app-level cascades existed; enabling FK enforcement on
          // dirty data would turn routine deletes into constraint errors.
          // Chapters are removed FIRST so the image pass also catches
          // images of chapters deleted here (images-first would strand
          // them — unreachable by any cascade once their parent is gone).
          await customStatement(
            'DELETE FROM chapter_tables WHERE manga_id IS NOT NULL AND '
            'manga_id NOT IN (SELECT id FROM manga_tables)',
          );
          await customStatement(
            'DELETE FROM image_tables WHERE chapter_id NOT IN '
            '(SELECT id FROM chapter_tables)',
          );
          await customStatement(
            'DELETE FROM library_tables WHERE manga_id NOT IN '
            '(SELECT id FROM manga_tables)',
          );
          await customStatement(
            'DELETE FROM relationship_tables WHERE manga_id NOT IN '
            '(SELECT id FROM manga_tables) OR tag_id NOT IN '
            '(SELECT id FROM tag_tables)',
          );

          // SQLite cannot ALTER-add FK constraints: recreate each child
          // table from the v3 definitions (alterTable with an empty
          // TableMigration copies rows into the rebuilt table).
          // TableMigration is drift's @experimental API; shipped migrations
          // depend on it, so the analyzer's experimental_member_use is
          // acknowledged here.
          //
          // chapter_tables cannot use TableMigration here: it recreates the
          // table from the LIVE Dart definition, and v8 (#218) dropped its
          // title-bearing unique keys — every intermediate version 3..7
          // would end up with the v8 shape (a v2 device upgrading to, say,
          // v6 would run with fewer constraints than its version claims,
          // and migrateAndValidate fails the pair). The statement below
          // pins the exact v3 shape instead — same technique as the
          // historical `path` column in from1To2, whose live definition
          // drifted the same way. Keep the columns, the five unique keys
          // and the FK byte-equivalent to drift_schema_v3.json: the
          // migration tests introspect this DDL and compare it against
          // the v3 fixtures. image_tables is pinned below for the same
          // reason: v9 (#258) dropped its url-bearing unique keys.
          // library/relationship are still recreated via TableMigration
          // because their live definitions never drifted from v3 — pin
          // them here as well before changing either one.
          //
          // One transaction, as alterTable uses for each of its tables: an
          // app killed between two of these statements would otherwise fail
          // on every later start, on a missing or an already existing table.
          await transaction(() async {
            await customStatement(
              'CREATE TABLE chapter_tables_new ('
              'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
              'id TEXT NOT NULL, manga_id TEXT NULL, title TEXT NULL, '
              'volume TEXT NULL, chapter TEXT NULL, '
              'translated_language TEXT NULL, scanlation_group TEXT NULL, '
              '"webUrl" TEXT NULL, readable_at INTEGER NULL, '
              'publish_at INTEGER NULL, last_read_at INTEGER NULL, '
              'PRIMARY KEY (id), '
              'UNIQUE (manga_id, webUrl, title), UNIQUE (manga_id, title), '
              'UNIQUE (manga_id, webUrl), UNIQUE (webUrl, title), '
              'UNIQUE (webUrl), '
              'FOREIGN KEY (manga_id) REFERENCES manga_tables (id) '
              'ON DELETE CASCADE)',
            );
            await customStatement(
              'INSERT INTO chapter_tables_new (created_at, updated_at, id, '
              'manga_id, title, volume, chapter, translated_language, '
              'scanlation_group, "webUrl", readable_at, publish_at, '
              'last_read_at) '
              'SELECT created_at, updated_at, id, manga_id, title, volume, '
              'chapter, translated_language, scanlation_group, "webUrl", '
              'readable_at, publish_at, last_read_at FROM chapter_tables',
            );
            // FK enforcement is off during migration steps (beforeOpen turns
            // it on afterwards), so DROP cannot cascade-delete image rows.
            await customStatement('DROP TABLE chapter_tables');
            await customStatement(
              'ALTER TABLE chapter_tables_new RENAME TO chapter_tables',
            );
            await customStatement(
              'CREATE TABLE image_tables_new ('
              'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
              'id TEXT NOT NULL, "order" INTEGER NOT NULL, '
              'chapter_id TEXT NOT NULL, web_url TEXT NOT NULL, '
              'PRIMARY KEY (id), '
              'UNIQUE (chapter_id, web_url, "order"), '
              'UNIQUE (chapter_id, web_url), UNIQUE (web_url, "order"), '
              'UNIQUE (chapter_id, "order"), '
              'FOREIGN KEY (chapter_id) REFERENCES chapter_tables (id) '
              'ON DELETE CASCADE)',
            );
            await customStatement(
              'INSERT INTO image_tables_new (created_at, updated_at, id, '
              '"order", chapter_id, web_url) '
              'SELECT created_at, updated_at, id, "order", chapter_id, '
              'web_url FROM image_tables',
            );
            await customStatement('DROP TABLE image_tables');
            await customStatement(
              'ALTER TABLE image_tables_new RENAME TO image_tables',
            );
          });
          // ignore: experimental_member_use
          await m.alterTable(TableMigration(libraryTables));
          // ignore: experimental_member_use
          await m.alterTable(TableMigration(relationshipTables));
        },
        from3To4: (m, schema) async {
          // Delete first: 'persistentImage' is no longer a `JobTypeEnum`
          // value, and a surviving row is NOT skippable. The generated
          // `$JobTablesTable.map` converts `type` through
          // `EnumNameConverter(JobTypeEnum.values)`, whose `fromSql` is
          // `values.byName(...)` — it THROWS on an unknown stored name, and it
          // throws while a joined query maps its rows, before `JobDao._parse`
          // sees one: `_parse`'s `firstWhereOrNull` guard is dead code for an
          // unknown name, not the safety net it looks like. Every joined read
          // that maps the row then errors out (the three list streams map all
          // rows, `single` its `limit(1)` head) and `JobManager` consumes
          // `single` with no `onError` on that path, so it escapes as an
          // unhandled async error every time the query re-runs. The row can
          // never become a `JobModel`, so the `finally` calling `JobDao.remove`
          // never runs and nothing else will ever drain it.
          await customStatement(
            "DELETE FROM job_tables WHERE type = 'persistentImage'",
          );
          await m.dropColumn(jobTables, 'path');
        },
        from4To5: (m, schema) async {
          // v5 (issue #131): persist artist credits and index the hot
          // join/filter paths. `m.addColumn` works here (unlike the
          // historical v1→v2 `path` case) because `artist` exists in the
          // live Dart table definition. The index SQL must stay
          // byte-identical to what drift generates for the @TableIndex
          // annotations — migrateAndValidate compares schema entities.
          await m.addColumn(mangaTables, mangaTables.artist);
          await m.createIndex(
            Index(
              'idx_relationship_manga_id',
              'CREATE INDEX idx_relationship_manga_id ON '
              'relationship_tables (manga_id)',
            ),
          );
          await m.createIndex(
            Index(
              'idx_job_chapter_id',
              'CREATE INDEX idx_job_chapter_id ON job_tables (chapter_id)',
            ),
          );
          await m.createIndex(
            Index(
              'idx_job_manga_id',
              'CREATE INDEX idx_job_manga_id ON job_tables (manga_id)',
            ),
          );
        },
        from5To6: (m, schema) async {
          // v6: tag uniqueness is per source. v5's global (tag_id, name)
          // key collided across scraped sources sharing genre slugs, and
          // TagDao's DO UPDATE upsert then rewrote the other source's row
          // to its own source ("stolen" rows). Steps run in this order:
          // dedupe (so the rebuild's new keys hold), rebuild, repair the
          // stolen rows' links, then invalidate scraped tag caches.

          // 1. Merge rows that v5 allowed but v6 keys reject (NULL tag_id
          // escaped v5's key; same slug with different names too) into the
          // lowest id of each group, moving their manga links first.
          for (final key in const ['name', 'tag_id']) {
            const dup = 'd.id > (SELECT MIN(k.id) FROM tag_tables k '
                'WHERE k.source = d.source AND k.{key} = d.{key})';
            await customStatement(
              'INSERT OR IGNORE INTO relationship_tables '
              '(created_at, updated_at, tag_id, manga_id) '
              'SELECT r.created_at, r.updated_at, '
              '(SELECT MIN(k.id) FROM tag_tables k WHERE '
              'k.source = d.source AND k.$key = d.$key), r.manga_id '
              'FROM relationship_tables r '
              'JOIN tag_tables d ON d.id = r.tag_id '
              'WHERE ${dup.replaceAll('{key}', key)}',
            );
            await customStatement(
              'DELETE FROM tag_tables AS d '
              'WHERE ${dup.replaceAll('{key}', key)}',
            );
          }
          // FK enforcement may be off during migration (no cascade).
          await customStatement(
            'DELETE FROM relationship_tables WHERE tag_id NOT IN '
            '(SELECT id FROM tag_tables)',
          );

          // 2. SQLite cannot drop a table-level UNIQUE: rebuild the table.
          // Row ids are copied, so relationship_tables stays valid.
          // ignore: experimental_member_use (see from2To3)
          await m.alterTable(TableMigration(tagTables));

          // 3. A stolen row is linked to manga of a different source than
          // its own. Recreate the tag under the manga's source and move
          // those links onto it. Tag and manga source are always equal
          // for honest links (MangaDao.reattach passes the manga source).
          const links = 'FROM relationship_tables r '
              'JOIN tag_tables t ON t.id = r.tag_id '
              'JOIN manga_tables m ON m.id = r.manga_id';
          const mismatch = '$links '
              'WHERE m.source IS NOT NULL AND t.source IS NOT NULL '
              'AND m.source <> t.source';
          await customStatement(
            'INSERT OR IGNORE INTO tag_tables '
            '(created_at, updated_at, name, source) '
            'SELECT MIN(t.created_at), MAX(t.updated_at), t.name, m.source '
            '$mismatch GROUP BY t.name, m.source',
          );
          await customStatement(
            'INSERT OR IGNORE INTO relationship_tables '
            '(created_at, updated_at, tag_id, manga_id) '
            'SELECT r.created_at, r.updated_at, n.id, r.manga_id $links '
            'JOIN tag_tables n ON n.source = m.source AND n.name = t.name '
            'WHERE m.source <> t.source',
          );
          await customStatement(
            'DELETE FROM relationship_tables WHERE rowid IN '
            '(SELECT r.rowid $mismatch)',
          );

          // 4. A source whose row was stolen has an incomplete cached genre
          // list, and which source lost rows is unknowable. Drop unlinked
          // scraped tags and clear scraped tag ids: GetTagsUseCase treats a
          // cache without tag ids as a miss and re-scrapes, and TagDao.adds
          // re-attaches the slugs by name, keeping every manga link.
          // 'Manga Dex' (MangaDexSourceExternal.name) is skipped: its ids
          // are API UUIDs that never collided.
          const scraped = "source IS NOT NULL AND source <> 'Manga Dex'";
          await customStatement(
            'DELETE FROM tag_tables WHERE $scraped AND id NOT IN '
            '(SELECT tag_id FROM relationship_tables)',
          );
          await customStatement(
            'UPDATE tag_tables SET tag_id = NULL WHERE $scraped',
          );
        },
        from6To7: (m, schema) async {
          // v7 (issue #115): editable JavaScript source scripts. A new
          // table only — no existing data is touched.
          await m.createTable(schema.sourceScriptTables);
        },
        from7To8: (m, schema) async {
          // v8 (issue #218): chapter uniqueness keys on the web URL only.
          // v7's title-bearing keys ({mangaId, webUrl, title},
          // {mangaId, title}, {webUrl, title}) collided for distinct
          // chapters sharing a title (the same number published by
          // different scanlation groups, "", "Extra"), and
          // ChapterDao.adds' DO UPDATE then overwrote the earlier row or
          // failed its images FK. SQLite cannot drop a table-level UNIQUE:
          // rebuild the table. The new keys are a subset of the old ones,
          // so no existing row violates them; row ids are copied, keeping
          // image_tables children and lastReadAt intact.
          // ignore: experimental_member_use (see from2To3)
          await m.alterTable(TableMigration(chapterTables));
        },
        from8To9: (m, schema) async {
          // v9 (issue #258): a page is unique per (chapter_id, order) only.
          // v8's url keys ({chapterId, webUrl}, {webUrl, order}) collided
          // for chapters sharing a banner at the same position and for a
          // url repeated in one chapter, and ImageDao.adds' REPLACE then
          // deleted the earlier page. Same rebuild as v8: the new key is
          // one of the old ones, so no existing row violates it.
          // ignore: experimental_member_use (see from2To3)
          await m.alterTable(TableMigration(imageTables));
        },
      ),
    );
  }

  Future<void> clear() {
    return transaction(() async {
      await batch((batch) {
        for (final table in allTables) {
          batch.deleteAll(table);
        }
      });
    });
  }

  Future<Uint8List> backup() {
    return backupDatabase(dbName: _executor.databaseName, database: this);
  }

  Future<void> restore({required Uint8List data}) async {
    return restoreDatabase(data: data, database: this, executor: _executor);
  }

  Future<Directory> databaseDirectory() => _executor.databaseDirectory();
}
