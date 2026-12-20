// Tests for SyncChaptersMixin logging (#245): sync must log counts and
// duration without serializing the full chapter list before/after into logs.
//
// Run with: fvm flutter test test/mixin/sync_chapters_mixin_test.dart
import 'package:core_analytics/core_analytics.dart';
import 'package:core_analytics/core_analytics.dart' as analytics;
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/mixin/sync_chapters_mixin.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockChapterDao extends Mock implements ChapterDao {}

class _MockLogBox extends Mock implements LogBox {}

class _TestSync with SyncChaptersMixin {}

void main() {
  late _MockChapterDao dao;
  late _MockLogBox logBox;
  late analytics.MemoryStorage memory;
  late _TestSync subject;

  setUpAll(() {
    registerFallbackValue(const <ChapterTablesCompanion, List<String>>{});
  });

  setUp(() {
    dao = _MockChapterDao();
    logBox = _MockLogBox();
    memory = analytics.MemoryStorage();
    when(() => logBox.storage).thenReturn(
      analytics.Storage(liveDataStorage: memory),
    );
    subject = _TestSync();
  });

  test('logs counts and duration without chapter JSON payloads (#245)',
      () async {
    final now = DateTime.utc(2026, 6, 1, 12);
    when(() => dao.adds(values: any(named: 'values'))).thenAnswer(
      (_) async => [
        ChapterModel(
          chapter: ChapterDrift(
            id: 'c-1',
            mangaId: 'm-1',
            title: 'Chapter 1',
            webUrl: 'https://example.com/ch/1',
            createdAt: now,
            updatedAt: now,
          ),
        ),
        ChapterModel(
          chapter: ChapterDrift(
            id: 'c-2',
            mangaId: 'm-1',
            title: 'Chapter 2',
            webUrl: 'https://example.com/ch/2',
            createdAt: now,
            updatedAt: now,
          ),
        ),
      ],
    );

    final result = await subject.sync(
      dao: dao,
      logBox: logBox,
      values: const [
        Chapter(
          id: 'c-1',
          mangaId: 'm-1',
          title: 'Chapter 1',
          webUrl: 'https://example.com/ch/1',
        ),
        Chapter(
          id: 'c-2',
          mangaId: 'm-1',
          title: 'Chapter 2',
          webUrl: 'https://example.com/ch/2',
        ),
      ],
    );

    expect(result, hasLength(2));
    final log = memory.data.whereType<LogEntryModel>().singleWhere(
      (e) => e.name == 'Sync Process' && e.message == 'Insert & Update Chapter',
    );
    final extra = log.extra ?? const <String, dynamic>{};
    expect(extra['before count'], equals(2));
    expect(extra['after count'], equals(2));
    expect(extra['duration'], isA<String>());
    expect((extra['duration'] as String).isNotEmpty, isTrue);
    expect(extra.containsKey('before data'), isFalse);
    expect(extra.containsKey('after data'), isFalse);
  });
}
