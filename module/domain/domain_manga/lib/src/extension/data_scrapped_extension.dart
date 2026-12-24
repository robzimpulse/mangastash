import 'package:core_analytics/core_analytics.dart';
import 'package:core_environment/core_environment.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';

extension MangaScrappedExtension on MangaScrapped {
  Future<Manga> convert({required LogBox logbox}) async {
    return Manga(
      id: id,
      title: title,
      coverUrl: Manga.coverOrNull(coverUrl),
      author: author,
      status: status,
      description: description,
      tags: tags?.map((e) => Tag(name: e)).toList(),
      webUrl: webUrl,
      createdAt: await createdAt?.asDateTime(logbox: logbox),
      updatedAt: await updatedAt?.asDateTime(logbox: logbox),
    );
  }
}

extension ChapterScrappedExtension on ChapterScrapped {
  Future<Chapter> convert({required LogBox logbox}) async {
    return Chapter(
      id: id,
      mangaId: mangaId,
      title: title,
      volume: volume,
      chapter: chapter,
      readableAt: await readableAt?.asDateTime(logbox: logbox),
      publishAt: await publishAt?.asDateTime(logbox: logbox),
      images: images,
      translatedLanguage: translatedLanguage,
      scanlationGroup: scanlationGroup,
      webUrl: webUrl,
      lastReadAt: await lastReadAt?.asDateTime(logbox: logbox),
      createdAt: await createdAt?.asDateTime(logbox: logbox),
      updatedAt: await updatedAt?.asDateTime(logbox: logbox),
    );
  }
}

extension TagScrappedExtension on TagScrapped {
  Tag convert() => Tag(id: id, name: name);
}

extension MangaExtension on Manga {
  Manga adjust() {
    return copyWith(status: toBeginningOfSentenceCase(status?.toLowerCase()));
  }
}

extension TagExtension on Tag {
  Tag adjust() {
    return copyWith(name: toBeginningOfSentenceCase(name?.toLowerCase()));
  }
}
