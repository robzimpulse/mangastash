// Tests for UpdateChapterUseCase's atomic delegation (#212): last-read and
// image removal must go straight to the two targeted ChapterDao statements
// instead of reading the chapter and writing every image row back. Incognito
// and empty-url short circuits must stay intact, and no path may call
// ChapterDao.search.
// Run with: fvm flutter test test/use_case/chapter/update_chapter_use_case_test.dart
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/src/use_case/chapter/update_chapter_use_case.dart';
import 'package:domain_manga/src/use_case/parameter/listen_setting_incognito_use_case.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';

class _MockChapterDao extends Mock implements ChapterDao {}

class _MockListenSettingIncognitoUseCase extends Mock
    implements ListenSettingIncognitoUseCase {}

void main() {
  late _MockChapterDao dao;
  late BehaviorSubject<bool> incognito;
  late UpdateChapterUseCase useCase;

  setUpAll(() {
    registerFallbackValue(DateTime(0));
    registerFallbackValue(<String>[]);
  });

  setUp(() {
    dao = _MockChapterDao();
    incognito = BehaviorSubject<bool>.seeded(false);

    final listen = _MockListenSettingIncognitoUseCase();
    when(() => listen.incognitoState).thenAnswer((_) => incognito.stream);
    when(
      () => dao.updateLastRead(
        chapterId: any(named: 'chapterId'),
        at: any(named: 'at'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => dao.removeImages(
        chapterId: any(named: 'chapterId'),
        webUrls: any(named: 'webUrls'),
      ),
    ).thenAnswer((_) async {});

    useCase = UpdateChapterUseCase(
      chapterDao: dao,
      listenSettingIncognitoUseCase: listen,
    );
  });

  tearDown(() async => await incognito.close());

  test('updateLastRead calls the DAO with the chapter id when not incognito',
      () async {
    await useCase.updateLastRead(chapterId: 'c1');

    verify(
      () => dao.updateLastRead(chapterId: 'c1', at: any(named: 'at')),
    ).called(1);
  });

  test('updateLastRead does nothing in incognito', () async {
    incognito.add(true);

    await useCase.updateLastRead(chapterId: 'c1');

    verifyNever(
      () => dao.updateLastRead(
        chapterId: any(named: 'chapterId'),
        at: any(named: 'at'),
      ),
    );
  });

  test('removeImage calls the DAO with the urls', () async {
    await useCase.removeImage(chapterId: 'c1', imageUrls: ['u1']);

    verify(
      () => dao.removeImages(chapterId: 'c1', webUrls: ['u1']),
    ).called(1);
  });

  test('removeImage with no urls does nothing', () async {
    await useCase.removeImage(chapterId: 'c1');

    verifyNoMoreInteractions(dao);
  });

  test('neither method reads the chapter', () async {
    await useCase.removeImage(chapterId: 'c1', imageUrls: ['u1']);
    await useCase.updateLastRead(chapterId: 'c1');

    verifyNever(() => dao.search(ids: any(named: 'ids')));
  });
}
