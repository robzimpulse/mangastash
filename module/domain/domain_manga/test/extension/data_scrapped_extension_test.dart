// Tests for ChapterScrappedExtension.convert date parsing (issue #251) and
// MangaScrappedExtension.convert placeholder covers (issue #195).
//
// Run with: fvm flutter test test/extension/data_scrapped_extension_test.dart
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:domain_manga/src/extension/data_scrapped_extension.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockLogBox extends Mock implements analytics.LogBox {}

void main() {
  test('MangaScrapped.convert drops a data: cover, so a saved one stays', () async {
    final logBox = MockLogBox();

    final placeholder = await const MangaScrapped(
      title: 'One Piece',
      coverUrl: 'data:image/gif;base64,R0lGOD',
    ).convert(logbox: logBox);
    expect(placeholder.coverUrl, null);
    expect(placeholder.toDrift.coverUrl.present, false);

    final real = await const MangaScrapped(
      title: 'One Piece',
      coverUrl: 'https://example.com/cover.jpg',
    ).convert(logbox: logBox);
    expect(real.coverUrl, 'https://example.com/cover.jpg');
  });

  group('ChapterScrappedExtension', () {
    late MockLogBox logBox;

    setUp(() {
      logBox = MockLogBox();
      when(
        () => logBox.storage,
      ).thenReturn(analytics.Storage(liveDataStorage: analytics.MemoryStorage()));
    });

    test(
      'ChapterScrapped.convert parses a shared comma date into both fields',
      () async {
        final chapter = await const ChapterScrapped(
          webUrl: 'https://example.com/c/1',
          readableAt: 'August 7, 2026',
          publishAt: 'August 7, 2026',
        ).convert(logbox: logBox);
        expect(chapter.readableAt, isNotNull);
        expect(chapter.publishAt, chapter.readableAt);
      },
    );
  });
}
