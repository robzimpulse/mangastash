import 'package:equatable/equatable.dart';

import '../../manga_service_drift.dart';

class DuplicatedMangaKey extends Equatable {
  final String? title;
  final String? source;

  const DuplicatedMangaKey({this.title, this.source});

  factory DuplicatedMangaKey.from(DuplicatedMangaQueryResult e) {
    return DuplicatedMangaKey(title: e.title, source: e.source);
  }

  @override
  List<Object?> get props => [title, source];
}

class DuplicatedChapterKey extends Equatable {
  final MangaDrift? manga;
  final String? chapter;
  final String? volume;
  final String? translatedLanguage;
  final String? scanlationGroup;

  const DuplicatedChapterKey({
    this.manga,
    this.chapter,
    this.volume,
    this.translatedLanguage,
    this.scanlationGroup,
  });

  factory DuplicatedChapterKey.from(DuplicatedChapterQueryResult e) {
    return DuplicatedChapterKey(
      manga: MangaDrift(
        createdAt: e.mangaCreatedAt,
        updatedAt: e.mangaUpdatedAt,
        id: e.mangaId,
        title: e.mangaTitle,
        coverUrl: e.mangaCoverUrl,
        author: e.mangaAuthor,
        status: e.mangaStatus,
        description: e.mangaDescription,
        webUrl: e.mangaWebUrl,
        source: e.mangaSource,
      ),
      chapter: e.chapterNumber,
      volume: e.chapterVolume,
      translatedLanguage: e.chapterTranslatedLanguage,
      scanlationGroup: e.chapterScanlationGroup,
    );
  }

  @override
  List<Object?> get props => [
    manga,
    chapter,
    volume,
    translatedLanguage,
    scanlationGroup,
  ];
}

class DuplicatedTagKey extends Equatable {
  final String? name;
  final String? source;

  const DuplicatedTagKey({this.name, this.source});

  factory DuplicatedTagKey.from(DuplicatedTagQueryResult e) {
    return DuplicatedTagKey(name: e.name, source: e.source);
  }

  @override
  List<Object?> get props => [name, source];
}

/// What the diagnostic cleanup deletes. The duplicate numbers count only the
/// copies to delete, not the copy that stays. Pages deleted together with
/// their chapter are not counted.
class DiagnosticCleanupSummary extends Equatable {
  final int duplicateChapters;
  final int duplicateTags;
  final int orphanChapters;
  final int orphanImages;

  const DiagnosticCleanupSummary({
    required this.duplicateChapters,
    required this.duplicateTags,
    required this.orphanChapters,
    required this.orphanImages,
  });

  /// True when there is nothing to delete.
  bool get isEmpty => props.every((e) => e == 0);

  @override
  List<Object?> get props => [
    duplicateChapters,
    duplicateTags,
    orphanChapters,
    orphanImages,
  ];
}

class IncompleteManga extends Equatable {
  final MangaDrift? manga;
  final List<IncompleteMangaRange> ranges;

  const IncompleteManga({this.manga, this.ranges = const []});

  @override
  List<Object?> get props => [manga, ranges];
}

class IncompleteMangaRange extends Equatable {
  final String? chapterStart;
  final String? chapterEnd;
  final double? estimatedMissingCount;

  const IncompleteMangaRange({
    this.chapterStart,
    this.chapterEnd,
    this.estimatedMissingCount,
  });

  @override
  List<Object?> get props => [chapterStart, chapterEnd, estimatedMissingCount];
}
