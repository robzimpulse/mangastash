// Tests for Manga.from's MangaDex mapping (issue #131): artist credits map
// to their own field instead of being dropped (or leaking into author).
//
// Run with: fvm flutter test test/src/manga_test.dart
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:manga_service_drift/manga_service_drift.dart';

void main() {
  test('Manga.from maps author and artist relationships separately (#131)', () {
    final data = MangaData.fromJson(<String, dynamic>{
      'id': 'm1',
      'type': 'manga',
      'attributes': <String, dynamic>{'chapterNumbersResetOnNewVolume': false},
      'relationships': <Map<String, dynamic>>[
        {
          'id': 'auth-1',
          'type': 'author',
          'attributes': {'name': 'Author One'},
        },
        {
          'id': 'art-1',
          'type': 'artist',
          'attributes': {'name': 'Artist One'},
        },
      ],
    });

    final manga = Manga.from(data: data);

    expect(manga.author, 'Author One');
    expect(manga.artist, 'Artist One');
  });

  // Review on #188: `.nonNulls.join(' | ')` yields '' — not null — when no
  // artist relationship exists. The empty string would persist into the
  // artist column (Value.absentIfNull('') is present) and render a trailing
  // separator in the detail credits, defeating the column's
  // nullable-for-absent intent.
  test('Manga.from maps a missing artist to null, not empty string (#188)', () {
    final data = MangaData.fromJson(<String, dynamic>{
      'id': 'm1',
      'type': 'manga',
      'attributes': <String, dynamic>{
        'chapterNumbersResetOnNewVolume': false,
      },
      'relationships': <Map<String, dynamic>>[
        {
          'id': 'auth-1',
          'type': 'author',
          'attributes': {'name': 'Author One'},
        },
      ],
    });

    final manga = Manga.from(data: data);

    expect(manga.artist, isNull);
  });

  group('Manga.from with texts in other languages (#378)', () {
    Manga from(
      Map<String, String> title, {
      List<Map<String, String>> altTitles = const [],
      Object description = const <String, String>{},
    }) => Manga.from(
      data: MangaData.fromJson(<String, dynamic>{
        'id': 'm1',
        'type': 'manga',
        'attributes': <String, dynamic>{
          'title': title,
          'altTitles': altTitles,
          'description': description,
        },
      }),
    );

    test('takes the name of the title when it has no other', () {
      expect(from({'pt-br': 'Two Ways'}).title, 'Two Ways');
    });

    test('an English or romanized name comes first', () {
      const own = {'ko': 'K'};
      expect(from(own, altTitles: [{'en': 'E'}]).title, 'E');
      expect(from(own, altTitles: [{'ja-ro': 'J'}]).title, 'J');
      expect(from(own, altTitles: [{'zh-ro': 'Z'}]).title, 'Z');
      expect(from(own, altTitles: [{'es': 'S'}]).title, 'K');
    });

    test('takes another language for the description, English first', () {
      Manga described(Object description) =>
          from({'en': 'E'}, description: description);

      expect(described({'pt-br': 'texto'}).description, 'texto');
      expect(
        described({'pt-br': 'texto', 'en': 'text'}).description,
        'text',
      );
      expect(described(<String>[]).description, null);
    });
  });

  // Issue #195: a source script once saved a 1x1 placeholder as the cover.
  test('Manga.fromDrift reads a data: cover as no cover (#195)', () {
    MangaDrift row(String? coverUrl) => MangaDrift(
      id: 'm1',
      coverUrl: coverUrl,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    const cover = 'https://example.com/cover.jpg';
    expect(Manga.fromDrift(row('data:image/gif;base64,R0lGOD')).coverUrl, null);
    expect(Manga.fromDrift(row(cover)).coverUrl, cover);
    expect(Manga.fromDrift(row(null)).coverUrl, null);
  });
}
