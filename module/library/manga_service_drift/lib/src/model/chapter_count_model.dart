import 'package:equatable/equatable.dart';

/// Number of chapters of one library title.
///
/// A chapter number counts once, whatever its languages and groups. Usage:
/// listen to `LibraryDao.chapterCounts`.
class ChapterCountModel extends Equatable {
  final String mangaId;

  /// Different chapters with a last-read date.
  final int read;

  /// All different chapters in the database.
  final int total;

  const ChapterCountModel({
    required this.mangaId,
    required this.read,
    required this.total,
  });

  @override
  List<Object?> get props => [mangaId, read, total];
}
