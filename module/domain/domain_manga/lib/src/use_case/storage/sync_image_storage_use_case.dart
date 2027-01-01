// SyncImageStorageUseCase: reconciles the image files on disk with the
// file table, for the Data Storage screen's refresh action, so ui_more does
// not depend on FileDao directly (#222). It also does this once at the start
// after a restore, because a backup has no image files (#321). That start also
// empties the cached title and chapter lists: they hold row ids of the old
// database, which the restored one does not have (#356).
//
// Usage: `await useCase.execute();`, and `useCase.executeAfterRestore()` at
// each app start.
import 'package:core_analytics/core_analytics.dart' show LogBox, LogBoxExtension;
import 'package:core_storage/core_storage.dart';

class SyncImageStorageUseCase {
  /// The stored flag that RestoreDatabaseUseCase sets to ask for a check.
  static const pendingKey = 'image_storage_check_pending';

  final FileDao _fileDao;
  final SearchMangaCacheManager _searchMangaCacheManager;
  final SearchChapterCacheManager _searchChapterCacheManager;
  final SharedPreferencesAsync _storage;
  final LogBox _log;

  const SyncImageStorageUseCase({
    required this._fileDao,
    required this._searchMangaCacheManager,
    required this._searchChapterCacheManager,
    required this._storage,
    required this._log,
  });

  Future<void> execute() => _fileDao.sync();

  /// Empties the cached lists and checks the image storage when a restore asked
  /// for it. Never throws: a failed check is logged and runs again at the next
  /// start.
  Future<void> executeAfterRestore() async {
    try {
      if (await _storage.getBool(pendingKey) != true) return;
      // First, because the user can already open a list.
      await _searchMangaCacheManager.emptyCache();
      await _searchChapterCacheManager.emptyCache();
      await execute();
      await _storage.remove(pendingKey);
    } catch (error, stackTrace) {
      _log.log(
        'Failed to check the stored data after a restore',
        error: error,
        stackTrace: stackTrace,
        name: runtimeType.toString(),
      );
    }
  }
}
