import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:file/file.dart';
import 'package:uuid/uuid.dart';

import '../database/database.dart';
import '../extension/file_system_entity_extension.dart';
import '../extension/non_empty_string_list_extension.dart';
import '../tables/file_tables.dart';

part 'file_dao.g.dart';

@DriftAccessor(tables: [FileTables])
class FileDao extends DatabaseAccessor<AppDatabase> with _$FileDaoMixin {
  FileDao(super.db);

  List<OrderingTerm Function($FileTablesTable)> get _clauses {
    return [(o) => OrderingTerm(expression: o.id, mode: OrderingMode.asc)];
  }

  SimpleSelectStatement<$FileTablesTable, FileDrift> get _selector {
    return select(fileTables)..orderBy(_clauses);
  }

  DeleteStatement<$FileTablesTable, FileDrift> get _deleter {
    return delete(fileTables);
  }

  Expression<bool> _filter({
    required $FileTablesTable f,
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> relativePaths = const [],
  }) {
    return [
      f.id.isIn(ids.nonEmpty.distinct),
      f.webUrl.isIn(webUrls.nonEmpty.distinct),
      f.relativePath.isIn(relativePaths.nonEmpty.distinct),
    ].fold(const Constant(false), (a, b) => a | b);
  }

  Future<List<FileDrift>> get _all => _selector.get();

  Future<List<FileDrift>> search({
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> relativePaths = const [],
  }) {
    final selector = _selector;
    selector.where(
      (f) => _filter(
        f: f,
        ids: ids,
        webUrls: webUrls,
        relativePaths: relativePaths,
      ),
    );
    return transaction(() => selector.get());
  }

  Future<FileDrift> addFromFile({
    required String webUrl,
    required File file,
  }) async {
    return transaction(() async {
      final ext = file.ext ?? '';
      final filename = [Uuid().v4(), if (ext.isNotEmpty) ext].join('.');
      final destination = (await directory()).childFile(filename);

      IOSink? sink;
      var sinkClosed = false;

      Future<void> cleanup() async {
        final open = sink;
        if (open != null && !sinkClosed) {
          try {
            await open.close();
          } catch (_) {}
        }
        try {
          await destination.delete();
        } catch (_) {}
      }

      try {
        await destination.create(recursive: true);
        final openSink = destination.openWrite();
        sink = openSink;
        await openSink.addStream(file.openRead());
        await openSink.flush();
        await openSink.close();
        sinkClosed = true;
      } catch (e) {
        await cleanup();
        rethrow;
      }

      final value = FileTablesCompanion.insert(
        webUrl: webUrl,
        relativePath: filename,
      );

      try {
        return await into(fileTables).insertReturning(
          value,
          mode: InsertMode.insertOrReplace,
        );
      } catch (e) {
        await cleanup();
        rethrow;
      }
    });
  }

  Future<Directory> directory() async {
    final root = await attachedDatabase.databaseDirectory();
    return root.childDirectory('file').create();
  }

  /// if [checkFile] is true then throw [FileSystemException] if file not
  /// exists otherwise return [File] from [FileDrift] data,
  Future<File> file(FileDrift data, {bool checkFile = true}) async {
    final file = (await directory()).childFile(data.relativePath);

    if (checkFile && !await file.exists()) {
      await remove(ids: [data.id]);

      throw FileSystemException(
        'File not found, deleting $data from database',
        file.path,
      );
    }

    return file;
  }

  /// Deletes records without a file, and files in [directory] without a record.
  ///
  /// An entry that cannot be deleted is skipped, so it does not undo the rest.
  /// The next call tries it again.
  Future<void> sync() async {
    // Runs inside a transaction so the row-cleanup and file-cleanup phases
    // are one atomic unit (#219). Note: the concurrent-race the issue
    // describes is unreachable in practice — addFromFile's transaction
    // holds the connection lock across the file copy, so sync's statements
    // already queue behind it on every executor this app uses (sequential
    // native, isolate-shared, wasm worker). The wrap is defense-in-depth:
    // it keeps the phases consistent if that ever changes.
    return transaction(() async {
      final present = <String>{};
      final missing = <String>[];
      for (final result in await _all) {
        final stored = await file(result, checkFile: false);
        if (await stored.exists()) {
          present.add(result.relativePath);
        } else {
          missing.add(result.id);
        }
      }

      /// remove [FileDrift] record that file not exists on storage
      await remove(ids: missing);

      /// remove [File] that do not exists on database
      final files = await directory().then((e) => e.list().toList());
      for (final file in files) {
        if (!present.contains(file.filename)) {
          try {
            await file.delete();
          } on FileSystemException catch (_) {}
        }
      }
    });
  }

  /// Deletes every [FileDrift] record and every file in [directory].
  ///
  /// An entry that cannot be deleted is skipped, so the others are still
  /// deleted. It has no record any more, so [sync] tries to delete it again.
  Future<void> clear() {
    return transaction(() async {
      await _deleter.go();

      final entries = await directory().then((e) => e.list().toList());
      for (final entry in entries) {
        try {
          await entry.delete();
        } on FileSystemException catch (_) {}
      }
    });
  }

  /// Deletes the records that match one of the lists, and returns them.
  ///
  /// The lists can have any length: each statement takes at most 450 values,
  /// below SQLite's limit for bind variables.
  Future<List<FileDrift>> remove({
    List<String> ids = const [],
    List<String> webUrls = const [],
    List<String> relativePaths = const [],
  }) {
    Future<List<FileDrift>> run(
      Expression<bool> Function($FileTablesTable) filter,
    ) => (_deleter..where(filter)).goAndReturn();

    return transaction(() async {
      return [
        for (final slice in ids.slices(450))
          ...await run((f) => _filter(f: f, ids: slice)),
        for (final slice in webUrls.slices(450))
          ...await run((f) => _filter(f: f, webUrls: slice)),
        for (final slice in relativePaths.slices(450))
          ...await run((f) => _filter(f: f, relativePaths: slice)),
      ];
    });
  }
}
