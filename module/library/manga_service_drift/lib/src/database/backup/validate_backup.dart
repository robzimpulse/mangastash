import 'package:sqlite3/common.dart';

/// Reports why a backup file was rejected by [validateBackup].
///
/// Callers catch this typed exception to present the single, predictable
/// "Failed restore backup" path; the [reason] is meant for the log.
class InvalidBackupException implements Exception {
  const InvalidBackupException(this.reason);

  /// Human-readable description of the failed rule.
  final String reason;

  @override
  String toString() => 'InvalidBackupException: $reason';
}

/// Tables present in every MangaStash backup since schema v1.
const Set<String> _requiredTables = {
  'chapter_tables',
  'file_tables',
  'image_tables',
  'job_tables',
  'library_tables',
  'manga_tables',
  'relationship_tables',
  'tag_tables',
};

/// Validates that [db] holds a working MangaStash backup, throwing
/// [InvalidBackupException] if any rule fails.
///
/// Checks, in order: `PRAGMA quick_check` returns `ok`; `user_version` is
/// between 1 and [schemaVersion] inclusive; and every [_requiredTables] name
/// exists in `sqlite_master`. A [SqliteException] raised while running the
/// checks (for example "file is not a database") is rethrown as
/// [InvalidBackupException] with the sqlite message as its reason.
///
/// Only `sqlite3/common.dart` is imported, so the same function validates a
/// native file and the wasm-backed bytes used by web restore.
///
/// Example: `validateBackup(db, schemaVersion: database.schemaVersion);`.
void validateBackup(CommonDatabase db, {required int schemaVersion}) {
  try {
    final integrity = db.select('PRAGMA quick_check').first.columnAt(0);
    if (integrity != 'ok') {
      throw InvalidBackupException('quick_check: $integrity');
    }

    final version = db.userVersion;
    if (version < 1 || version > schemaVersion) {
      throw InvalidBackupException(
        'user_version $version outside 1..$schemaVersion',
      );
    }

    final names = db
        .select("SELECT name FROM sqlite_master WHERE type = 'table'")
        .map((row) => row.columnAt(0) as String)
        .toSet();
    final missing = _requiredTables.difference(names);
    if (missing.isNotEmpty) {
      final sorted = missing.toList()..sort();
      throw InvalidBackupException('Missing tables: ${sorted.join(', ')}');
    }
  } on SqliteException catch (e) {
    throw InvalidBackupException(e.message);
  }
}
