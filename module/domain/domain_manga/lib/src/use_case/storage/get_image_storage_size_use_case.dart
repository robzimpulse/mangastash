// GetImageStorageSizeUseCase: total bytes of the persisted image files, for
// the Data Storage screen's image storage size, so ui_more does not depend
// on FileDao directly (#222).
//
// Usage: `final bytes = await useCase.execute();`
import 'package:core_storage/core_storage.dart';

class GetImageStorageSizeUseCase {
  final FileDao _fileDao;

  const GetImageStorageSizeUseCase({required this._fileDao});

  Future<int> execute() async => (await _fileDao.directory()).size;
}
