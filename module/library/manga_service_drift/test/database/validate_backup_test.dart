/// Unit tests for [validateBackup].
///
/// The rules are exercised on real SQLite files built from drift's generated
/// historical schemas. Keeping the checks in a pure function over
/// [CommonDatabase] means the same rules apply to the wasm VFS used on web.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/src/database/backup/validate_backup.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import '../drift/database/generated/schema_v1.dart';
import '../drift/database/generated/schema_v7.dart';

/// Creates a backup from a generated historical drift schema.
///
/// [build] is a generated database constructor (for example `DatabaseAtV7.new`).
/// The returned bytes already carry the schema's `user_version`: drift sets it
/// while creating the schema on the first query.
Future<Uint8List> bytesOf(GeneratedDatabase Function(QueryExecutor) build) async {
  final dir = Directory.systemTemp.createTempSync('validate_backup_src');
  final file = File('${dir.path}/backup.sqlite');
  final db = build(NativeDatabase(file));
  await db.customSelect('SELECT 1').get();
  await db.close();
  final bytes = file.readAsBytesSync();
  dir.deleteSync(recursive: true);
  return bytes;
}

/// Opens [bytes] in a throwaway file; the handle and file are disposed at
/// tear-down so every test can use its own independent connection.
CommonDatabase openBytes(Uint8List bytes) {
  final dir = Directory.systemTemp.createTempSync('validate_backup_open');
  final file = File('${dir.path}/backup.sqlite')..writeAsBytesSync(bytes);
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = sqlite3.open(file.path);
  addTearDown(db.dispose);
  return db;
}

/// Rewrites [bytes] after applying [mutate] through a raw sqlite3 handle.
Uint8List mutateBytes(Uint8List bytes, void Function(CommonDatabase) mutate) {
  final dir = Directory.systemTemp.createTempSync('validate_backup_mutate');
  final file = File('${dir.path}/backup.sqlite')..writeAsBytesSync(bytes);
  final db = sqlite3.open(file.path);
  mutate(db);
  db.dispose();
  final result = Uint8List.fromList(file.readAsBytesSync());
  dir.deleteSync(recursive: true);
  return result;
}

void main() {
  late Uint8List current;

  setUp(() async {
    current = await bytesOf(DatabaseAtV7.new);
  });

  test('accepts current backup', () {
    expect(
      () => validateBackup(openBytes(current), schemaVersion: 7),
      returnsNormally,
    );
  });

  test('accepts v1 backup', () async {
    final v1 = await bytesOf(DatabaseAtV1.new);
    expect(
      () => validateBackup(openBytes(v1), schemaVersion: 7),
      returnsNormally,
    );
  });

  test('rejects empty bytes', () {
    expect(
      () => validateBackup(openBytes(Uint8List(0)), schemaVersion: 7),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects random bytes', () {
    final random = Uint8List.fromList(List.generate(4096, (i) => i % 251));
    expect(
      () => validateBackup(openBytes(random), schemaVersion: 7),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects truncated backup', () {
    final truncated = Uint8List.sublistView(current, 0, current.length ~/ 2);
    expect(
      () => validateBackup(openBytes(truncated), schemaVersion: 7),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects unrelated sqlite db', () {
    final unrelated = mutateBytes(
      Uint8List(0),
      (db) => db.execute('CREATE TABLE t(id)'),
    );
    expect(
      () => validateBackup(openBytes(unrelated), schemaVersion: 7),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects user_version 0', () {
    final versionZero = mutateBytes(current, (db) => db.userVersion = 0);
    expect(
      () => validateBackup(openBytes(versionZero), schemaVersion: 7),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects newer schema', () {
    expect(
      () => validateBackup(openBytes(current), schemaVersion: 6),
      throwsA(isA<InvalidBackupException>()),
    );
  });

  test('rejects missing required table', () {
    final missing = mutateBytes(
      current,
      (db) => db.execute('DROP TABLE tag_tables'),
    );
    InvalidBackupException? thrown;
    try {
      validateBackup(openBytes(missing), schemaVersion: 7);
    } on InvalidBackupException catch (e) {
      thrown = e;
    }
    expect(thrown, isA<InvalidBackupException>());
    expect(thrown!.reason, contains('tag_tables'));
  });
}
