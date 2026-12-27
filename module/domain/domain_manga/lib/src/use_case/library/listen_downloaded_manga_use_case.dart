// ListenDownloadedMangaUseCase: the ids of the titles that have at least one
// downloaded chapter, for the Library with Downloaded Only on (#329).
//
// Usage: `useCase.execute().listen(...)`.
import 'package:core_storage/core_storage.dart';

/// Reports the titles with a downloaded chapter, again after each change.
class ListenDownloadedMangaUseCase {
  final ChapterDao _chapterDao;

  const ListenDownloadedMangaUseCase({required this._chapterDao});

  /// The set can hold titles that are not in the library.
  Stream<Set<String>> execute() => _chapterDao.downloadedMangaIds;
}
