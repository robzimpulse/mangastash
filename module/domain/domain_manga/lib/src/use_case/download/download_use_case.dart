// DownloadUseCase: queues chapter downloads (issue #321). JobManager
// implements it.
//
// Usage: `locator<DownloadUseCase>().downloadChapter(...)`.
import 'package:entity_manga_external/entity_manga_external.dart';

/// Downloads keep their pages in the image storage until the user deletes
/// them; a prefetch only fills the image cache.
abstract class DownloadUseCase {
  /// Queues all chapters of a title.
  void downloadManga({
    required String mangaId,
    required SourceExternal source,
  });

  /// Queues one chapter.
  void downloadChapter({
    required String mangaId,
    required String chapterId,
    required SourceExternal source,
  });

  /// Chapters with a download job in the queue. Prefetch does not count.
  Stream<Set<String>> get downloadingChapterIdsStream;
}
