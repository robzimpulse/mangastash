/// Interface for queueing chapter downloads that keep their pages in the
/// image storage until the user deletes them (issue #321).
///
/// Usage: resolve from the locator after `DomainMangaRegistrar` has run.
import 'package:entity_manga_external/entity_manga_external.dart';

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
