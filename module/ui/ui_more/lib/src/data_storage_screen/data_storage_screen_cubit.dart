import 'dart:developer';
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:file/file.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'data_storage_screen_state.dart';

class DataStorageScreenCubit extends Cubit<DataStorageScreenState>
    with AutoSubscriptionMixin {
  static const _maxBackups = 10;

  final GetBackupPathUseCase _getBackupPathUseCase;
  final BackupDatabaseUseCase _backupDatabaseUseCase;
  final RestoreDatabaseUseCase _restoreDatabaseUseCase;

  DataStorageScreenCubit({
    DataStorageScreenState initialState = const DataStorageScreenState(),
    required this._getBackupPathUseCase,
    required this._backupDatabaseUseCase,
    required this._restoreDatabaseUseCase,
  }) : super(initialState);

  Future<void> addBackupFromDatabase() async {
    // The flag covers the dump as well as the write: a second tap while the
    // dump runs would run a second backup (issue #221).
    if (state.isLoadingBackup) return;
    emit(state.copyWith(isLoadingBackup: true));
    try {
      await _writeBackup(await _backupDatabaseUseCase.execute());
    } finally {
      emit(state.copyWith(isLoadingBackup: false));
    }
  }

  /// Imports [data] as a new backup. Returns false, and writes nothing, when
  /// a backup is already running.
  ///
  /// Throws when writing fails; [isLoadingBackup] is always reset.
  Future<bool> addBackupFromData({required Uint8List data}) async {
    if (state.isLoadingBackup) return false;
    emit(state.copyWith(isLoadingBackup: true));
    try {
      await _writeBackup(data);
    } finally {
      emit(state.copyWith(isLoadingBackup: false));
    }
    return true;
  }

  /// Writes [data] as a new timestamped backup file, prunes old backups past
  /// the cap of 10, then refreshes the list. A refresh error is only logged:
  /// the backup is written, and a retry would write a second one.
  Future<void> _writeBackup(Uint8List data) async {
    final filename = '${DateTime.timestamp().microsecondsSinceEpoch}.sqlite';
    final dir = _getBackupPathUseCase.backupPath;
    await dir.childFile(filename).writeAsBytes(data);
    await _pruneOldBackups(dir);
    try {
      await refreshListBackup();
    } catch (error, stackTrace) {
      log('refresh backup list failed', error: error, stackTrace: stackTrace);
    }
  }

  /// Keeps only the newest [_maxBackups] backups (timestamp names sort
  /// chronologically) and deletes the rest. Files that are not backups
  /// (anything not named `*.sqlite`) are left alone.
  Future<void> _pruneOldBackups(Directory dir) async {
    final files = await _listBackupFiles(dir);
    if (files.length <= _maxBackups) return;
    for (final file in files.take(files.length - _maxBackups)) {
      await file.delete();
    }
  }

  Future<void> refreshListBackup() async {
    final dir = _getBackupPathUseCase.backupPath;
    emit(state.copyWith(isLoadingListBackup: true));
    try {
      final files = await _listBackupFiles(dir);
      emit(state.copyWith(listBackup: files));
    } finally {
      // A listing error must not strand the flag (#221).
      emit(state.copyWith(isLoadingListBackup: false));
    }
  }

  /// Backup files of [dir] named `*.sqlite`, sorted oldest-first — the same
  /// set the rotation prunes, so the list and the cap stay consistent.
  Future<List<File>> _listBackupFiles(Directory dir) async {
    return (await dir.list().toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('.sqlite'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  Future<void> deleteBackup(File file) async {
    await file.delete();
    await refreshListBackup();
  }

  /// Restores the database from [file].
  ///
  /// Throws when reading or restoring fails; [isRestoring] is always reset.
  /// The caller must restart the app afterwards to pick up the new data.
  Future<void> restoreBackup(File file) async {
    emit(state.copyWith(isRestoring: true));
    try {
      await _restoreDatabaseUseCase.execute(data: await file.readAsBytes());
    } finally {
      emit(state.copyWith(isRestoring: false));
    }
  }
}
