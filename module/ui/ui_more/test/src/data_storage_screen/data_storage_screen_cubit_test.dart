/// Tests for [DataStorageScreenCubit]: backup writing with rotation,
/// loading-flag safety on failure, and restore state toggling.
import 'dart:async';
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui_more/src/data_storage_screen/data_storage_screen_cubit.dart';

class _MockBackupDatabaseUseCase extends Mock
    implements BackupDatabaseUseCase {}

class _MockRestoreDatabaseUseCase extends Mock
    implements RestoreDatabaseUseCase {}

class _MockGetBackupPathUseCase extends Mock implements GetBackupPathUseCase {}

class _MockDirectory extends Mock implements Directory {}

class _MockFile extends Mock implements File {}

void main() {
  late _MockBackupDatabaseUseCase backupDatabaseUseCase;
  late _MockRestoreDatabaseUseCase restoreDatabaseUseCase;
  late _MockGetBackupPathUseCase getBackupPathUseCase;
  late Directory backupDir;
  late DataStorageScreenCubit cubit;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  setUp(() {
    backupDatabaseUseCase = _MockBackupDatabaseUseCase();
    restoreDatabaseUseCase = _MockRestoreDatabaseUseCase();
    getBackupPathUseCase = _MockGetBackupPathUseCase();
    backupDir = MemoryFileSystem().directory(
      '/backups',
    )..createSync(recursive: true);
    when(() => getBackupPathUseCase.backupPath).thenReturn(backupDir);
    cubit = DataStorageScreenCubit(
      backupDatabaseUseCase: backupDatabaseUseCase,
      restoreDatabaseUseCase: restoreDatabaseUseCase,
      getBackupPathUseCase: getBackupPathUseCase,
    );
  });

  group('addBackupFromData', () {
    test('writes the backup and prunes the oldest ones past 10 total', () async {
      for (var i = 0; i < 12; i++) {
        backupDir
            .childFile('${1000000000000000 + i}.sqlite')
            .writeAsStringSync('old-$i');
      }
      when(
        () => backupDatabaseUseCase.execute(),
      ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));

      await cubit.addBackupFromDatabase();

      final names =
          backupDir
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .toList()
            ..sort();
      expect(names, hasLength(10));
      expect(names.first, equals('1000000000000003.sqlite'));
      expect(cubit.state.isLoadingBackup, isFalse);
    });

    test('rotation ignores non-backup files in the directory', () async {
      backupDir.childFile('notes.txt').writeAsStringSync('not a backup');
      for (var i = 0; i < 12; i++) {
        backupDir
            .childFile('${1000000000000000 + i}.sqlite')
            .writeAsStringSync('old-$i');
      }
      when(
        () => backupDatabaseUseCase.execute(),
      ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));

      await cubit.addBackupFromDatabase();

      expect(backupDir.childFile('notes.txt').existsSync(), isTrue);
      final names =
          backupDir
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .where((name) => name.endsWith('.sqlite'))
              .toList()
            ..sort();
      expect(names, hasLength(10));
    });

    test('resets isLoadingBackup and rethrows when writing fails', () async {
      final mockDir = _MockDirectory();
      final mockFile = _MockFile();
      when(() => getBackupPathUseCase.backupPath).thenReturn(mockDir);
      when(() => mockDir.childFile(any())).thenReturn(mockFile);
      when(() => mockFile.writeAsBytes(any())).thenThrow(Exception('locked'));

      await expectLater(
        cubit.addBackupFromData(data: Uint8List.fromList([1])),
        throwsA(isA<Exception>()),
      );
      expect(cubit.state.isLoadingBackup, isFalse);
    });
  });

  group('refreshListBackup', () {
    test('lists only .sqlite backup files', () async {
      backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
      backupDir.childFile('notes.txt').writeAsStringSync('stray');

      await cubit.refreshListBackup();

      expect(
        cubit.state.listBackup.map((file) => file.uri.pathSegments.last),
        equals(['1000.sqlite']),
      );
      expect(cubit.state.isLoadingListBackup, isFalse);
    });
  });

  group('restoreBackup', () {
    Future<File> seedBackupFile() async {
      return backupDir.childFile('1000.sqlite')
        ..writeAsStringSync('restore-me');
    }

    test('restores the file bytes and clears isRestoring when done', () async {
      final file = await seedBackupFile();
      when(() => restoreDatabaseUseCase.execute(data: any(named: 'data')))
          .thenAnswer((invocation) async {
        expect(cubit.state.isRestoring, isTrue);
      });

      await cubit.restoreBackup(file);

      final captured =
          verify(
            () => restoreDatabaseUseCase.execute(data: captureAny(named: 'data')),
          ).captured.single as Uint8List;
      expect(captured, equals(Uint8List.fromList('restore-me'.codeUnits)));
      expect(cubit.state.isRestoring, isFalse);
    });

    test('rethrows and clears isRestoring when the restore fails', () async {
      final file = await seedBackupFile();
      when(
        () => restoreDatabaseUseCase.execute(data: any(named: 'data')),
      ).thenThrow(Exception('corrupt backup'));

      await expectLater(
        cubit.restoreBackup(file),
        throwsA(isA<Exception>()),
      );
      expect(cubit.state.isRestoring, isFalse);
    });
  });

  group('backup flow guards (#221)', () {
    test('a second tap while the dump runs does not start another backup (#221)', () async {
      final gate = Completer<Uint8List>();
      var calls = 0;
      when(() => backupDatabaseUseCase.execute()).thenAnswer((_) {
        calls++;
        return gate.future;
      });

      final first = cubit.addBackupFromDatabase();
      await Future<void>.delayed(Duration.zero);
      // The dump is still running: this tap must be a guarded no-op — the
      // old code ran a second full backup concurrently.
      await cubit.addBackupFromDatabase();
      gate.complete(Uint8List.fromList([1]));

      await first;

      expect(calls, 1);
      expect(cubit.state.isLoadingBackup, isFalse);
    });

    test('a failing listing does not strand isLoadingListBackup (#221)', () async {
      final throwingDir = _MockDirectory();
      when(() => getBackupPathUseCase.backupPath).thenReturn(throwingDir);
      when(() => throwingDir.list()).thenThrow(Exception('list failed'));

      await expectLater(cubit.refreshListBackup(), throwsA(anything));
      expect(cubit.state.isLoadingListBackup, isFalse);
    });
  });

  group('import guards (#269)', () {
    test('a second import while one runs returns false', () async {
      final gate = Completer<File>();
      final mockDir = _MockDirectory();
      final mockFile = _MockFile();
      when(() => getBackupPathUseCase.backupPath).thenReturn(mockDir);
      when(() => mockDir.childFile(any())).thenReturn(mockFile);
      when(() => mockDir.list()).thenAnswer((_) => const Stream.empty());
      when(
        () => mockFile.writeAsBytes(any()),
      ).thenAnswer((_) => gate.future);

      final first = cubit.addBackupFromData(data: Uint8List.fromList([1]));
      final second = cubit.addBackupFromData(data: Uint8List.fromList([2]));
      gate.complete(mockFile);

      expect(await second, isFalse);
      expect(await first, isTrue);
      verify(() => mockFile.writeAsBytes(any())).called(1);
    });

    test('the list is fresh when the import completes', () async {
      await cubit.addBackupFromData(data: Uint8List.fromList([1]));

      expect(cubit.state.listBackup, hasLength(1));
    });
  });

  test('a listing error after a good write does not fail the import', () async {
    final mockDir = _MockDirectory();
    final mockFile = _MockFile();
    var listings = 0;
    when(() => getBackupPathUseCase.backupPath).thenReturn(mockDir);
    when(() => mockDir.childFile(any())).thenReturn(mockFile);
    when(
      () => mockFile.writeAsBytes(any()),
    ).thenAnswer((_) async => mockFile);
    // The first listing is for the pruning, the second for the screen.
    when(() => mockDir.list()).thenAnswer((_) {
      if (++listings > 1) throw Exception('list failed');
      return const Stream.empty();
    });

    expect(
      await cubit.addBackupFromData(data: Uint8List.fromList([1])),
      isTrue,
    );
    expect(listings, 2);
    expect(cubit.state.isLoadingBackup, isFalse);
  });
}
