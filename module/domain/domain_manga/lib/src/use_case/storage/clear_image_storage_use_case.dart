// ClearImageStorageUseCase: deletes every stored image file and its row in
// the file table, for the Data Storage screen's delete action, so ui_more
// does not depend on FileDao directly (#259).
//
// Usage: `await useCase.execute();`
import 'package:core_storage/core_storage.dart';

/// Deletes all stored images.
class ClearImageStorageUseCase {
  final FileDao _fileDao;

  const ClearImageStorageUseCase({required this._fileDao});

  /// Deletes every stored image file and row. A file that cannot be deleted
  /// does not stop the others.
  Future<void> execute() => _fileDao.clear();
}
