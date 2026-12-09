// SyncImageStorageUseCase: reconciles the image files on disk with the
// file table, for the Data Storage screen's refresh action, so ui_more does
// not depend on FileDao directly (#222).
//
// Usage: `await useCase.execute();`
import 'package:core_storage/core_storage.dart';

class SyncImageStorageUseCase {
  final FileDao _fileDao;

  const SyncImageStorageUseCase({required this._fileDao});

  Future<void> execute() => _fileDao.sync();
}
