// UpdateChapterUseCase: single-purpose chapter mutations issued by the reader
// (last-read on close, broken-image removal). Each delegates to one atomic
// ChapterDao statement, so concurrent calls never rewrite unrelated image rows
// or move a newer last-read timestamp backwards (issue #212).
//
// Usage: obtain from the locator; call `updateLastRead(chapterId:)` on reader
// close and `removeImage(chapterId:, imageUrls:)` on image load errors.
import 'package:core_storage/core_storage.dart';

import '../parameter/listen_setting_incognito_use_case.dart';

class UpdateChapterUseCase {
  final ListenSettingIncognitoUseCase _listenSettingIncognitoUseCase;
  final ChapterDao _chapterDao;

  UpdateChapterUseCase({
    required this._chapterDao,
    required this._listenSettingIncognitoUseCase,
  });

  /// Removes only the given urls from this chapter.
  ///
  /// An empty [imageUrls] is a no-op; the DAO handles the scoped DELETE in a
  /// single statement, so a concurrent removal is never resurrected.
  /// Usage: `await removeImage(chapterId: id, imageUrls: [url])`.
  Future<void> removeImage({
    required String chapterId,
    List<String> imageUrls = const [],
  }) async {
    if (imageUrls.isEmpty) return;

    await _chapterDao.removeImages(
      chapterId: chapterId,
      webUrls: imageUrls,
    );
  }

  /// Advances this chapter's last-read timestamp to now unless incognito.
  ///
  /// The DAO's conditional UPDATE keeps an existing newer timestamp, so a
  /// late reader close cannot move it backwards. Usage: `await
  /// updateLastRead(chapterId: id)`.
  Future<void> updateLastRead({required String chapterId}) async {
    if (_listenSettingIncognitoUseCase.incognitoState.valueOrNull ?? false) {
      return;
    }
    await _chapterDao.updateLastRead(
      chapterId: chapterId,
      at: DateTime.now(),
    );
  }
}
