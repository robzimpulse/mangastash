/// Widget tests for DataStorageScreen error surfacing: failed backup and
/// restore actions must show a failure snackbar instead of crashing the
/// handler or reporting success, and an in-flight restore must surface a
/// blocking indicator while it runs. The rows of the image cache and the image
/// storage show a readable size. Their actions run one at a time and say when
/// they failed (#372).
import 'dart:async';
import 'dart:typed_data';

import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/data_storage_screen/data_storage_screen.dart';
import 'package:ui_more/src/data_storage_screen/data_storage_screen_cubit.dart';

class _MockBackupDatabaseUseCase extends Mock
    implements BackupDatabaseUseCase {}

class _MockRestoreDatabaseUseCase extends Mock
    implements RestoreDatabaseUseCase {}

class _MockGetBackupPathUseCase extends Mock implements GetBackupPathUseCase {}

class _MockImagesCacheManager extends Mock implements ImagesCacheManager {}

class _MockGetImageStorageSizeUseCase extends Mock
    implements GetImageStorageSizeUseCase {}

class _MockSyncImageStorageUseCase extends Mock
    implements SyncImageStorageUseCase {}

class _MockClearImageStorageUseCase extends Mock
    implements ClearImageStorageUseCase {}

class _MockFileSaverUseCase extends Mock implements FileSaverUseCase {}

class _MockFilePickerUseCase extends Mock implements FilePickerUseCase {}

class _MockDirectory extends Mock implements Directory {}

class _MockFile extends Mock implements File {}

class _FakeServiceLocator extends Fake implements ServiceLocator {}

/// Knows whether a call runs inside an own window (#301).
class _FakeRunOwnWindowUseCase implements RunOwnWindowUseCase {
  bool isOpen = false;

  @override
  Future<T> runOwnWindow<T>(Future<T> Function() open) async {
    isOpen = true;
    try {
      return await open();
    } finally {
      isOpen = false;
    }
  }
}

/// Calls [onShare] instead of opening the system sheet.
class _FakeSharePlatform extends SharePlatform {
  _FakeSharePlatform(this.onShare);

  final VoidCallback onShare;

  @override
  Future<ShareResult> share(ShareParams params) async {
    onShare();
    return const ShareResult('', ShareResultStatus.success);
  }
}

void main() {
  late _MockBackupDatabaseUseCase backupDatabaseUseCase;
  late _MockRestoreDatabaseUseCase restoreDatabaseUseCase;
  late _MockGetBackupPathUseCase getBackupPathUseCase;
  late _MockImagesCacheManager imageCacheManager;
  late _MockGetImageStorageSizeUseCase getImageStorageSizeUseCase;
  late _MockSyncImageStorageUseCase syncImageStorageUseCase;
  late _MockClearImageStorageUseCase clearImageStorageUseCase;
  late _MockFileSaverUseCase fileSaverUseCase;
  late _MockFilePickerUseCase filePickerUseCase;
  late _FakeRunOwnWindowUseCase runOwnWindowUseCase;
  late Directory backupDir;
  late DataStorageScreenCubit cubit;

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<String>[]);
  });

  setUp(() {
    backupDatabaseUseCase = _MockBackupDatabaseUseCase();
    restoreDatabaseUseCase = _MockRestoreDatabaseUseCase();
    getBackupPathUseCase = _MockGetBackupPathUseCase();
    imageCacheManager = _MockImagesCacheManager();
    getImageStorageSizeUseCase = _MockGetImageStorageSizeUseCase();
    syncImageStorageUseCase = _MockSyncImageStorageUseCase();
    clearImageStorageUseCase = _MockClearImageStorageUseCase();
    fileSaverUseCase = _MockFileSaverUseCase();
    filePickerUseCase = _MockFilePickerUseCase();
    runOwnWindowUseCase = _FakeRunOwnWindowUseCase();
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

  /// Pumps several frames: [WidgetTester.pumpAndSettle] times out while
  /// something on the screen loads, and animations (tile expansion, popup
  /// menu, snackbar) need an extra frame after finishing.
  Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<bool?> Function()? onClearImageCacheConfirmation,
    Future<bool?> Function()? onClearImageStorageConfirmation,
    Future<int> Function()? onReadSize,
  }) async {
    final readSize = onReadSize ?? () async => 0;
    when(
      () => getImageStorageSizeUseCase.execute(),
    ).thenAnswer((_) => readSize());
    when(() => imageCacheManager.getSize()).thenAnswer((_) => readSize());

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<DataStorageScreenCubit>.value(
          value: cubit,
          child: DataStorageScreen(
            imageCacheManager: imageCacheManager,
            fileSaverUseCase: fileSaverUseCase,
            filePickerUseCase: filePickerUseCase,
            runOwnWindowUseCase: runOwnWindowUseCase,
            getImageStorageSizeUseCase: getImageStorageSizeUseCase,
            syncImageStorageUseCase: syncImageStorageUseCase,
            clearImageStorageUseCase: clearImageStorageUseCase,
            onRestoreBackupConfirmation: () async => true,
            onClearImageCacheConfirmation: onClearImageCacheConfirmation,
            onClearImageStorageConfirmation: onClearImageStorageConfirmation,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Backup and Restore'));
    await pumpFrames(tester);
  }

  /// Pumps [DataStorageScreen] on top of a base page on a real route, so the
  /// app bar back button exists and pop-blocking can be exercised. Returns the
  /// function that leaves the screen like the browser's Back button: it does
  /// not ask [PopScope].
  ///
  /// With [onStart] the app is inside a [WrapperScreen] that calls it at each
  /// start.
  Future<VoidCallback> pumpScreenOnRoute(
    WidgetTester tester, {
    Future<bool?> Function()? onDeleteBackupConfirmation,
    VoidCallback? onStart,
  }) async {
    when(() => getImageStorageSizeUseCase.execute()).thenAnswer((_) async => 0);
    when(() => imageCacheManager.getSize()).thenAnswer((_) async => 0);

    final navigatorKey = GlobalKey<NavigatorState>();
    final app = MaterialApp(
      navigatorKey: navigatorKey,
      home: const Scaffold(body: Center(child: Text('More'))),
    );
    await tester.pumpWidget(
      onStart == null
          ? app
          : WrapperScreen(
              locatorBuilder: () async {
                onStart();
                return _FakeServiceLocator();
              },
              appScreenBuilder: (_, __) => app,
              splashScreenBuilder: (_) => const SizedBox(),
              errorScreenBuilder: (_, __) => const SizedBox(),
            ),
    );
    await pumpFrames(tester);
    navigatorKey.currentState!.push(
      MaterialPageRoute(
        builder: (context) => BlocProvider<DataStorageScreenCubit>.value(
          value: cubit,
          child: DataStorageScreen(
            imageCacheManager: imageCacheManager,
            fileSaverUseCase: fileSaverUseCase,
            filePickerUseCase: filePickerUseCase,
            runOwnWindowUseCase: runOwnWindowUseCase,
            getImageStorageSizeUseCase: getImageStorageSizeUseCase,
            syncImageStorageUseCase: syncImageStorageUseCase,
            clearImageStorageUseCase: clearImageStorageUseCase,
            onRestoreBackupConfirmation: () async => true,
            onDeleteBackupConfirmation:
                onDeleteBackupConfirmation ?? () async => false,
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Backup and Restore'));
    await pumpFrames(tester);
    return () =>
        navigatorKey.currentState!.popUntil((route) => route.isFirst);
  }

  testWidgets('in-flight restore shows indicator and blocks back navigation', (
    tester,
  ) async {
    backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
    await cubit.refreshListBackup();
    final restoreDone = Completer<void>();
    when(
      () => restoreDatabaseUseCase.execute(data: any(named: 'data')),
    ).thenAnswer((_) => restoreDone.future);
    await pumpScreenOnRoute(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester);
    await tester.tap(find.text('Restore'));
    await pumpFrames(tester);

    expect(find.text('Restoring backup data...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await pumpFrames(tester);
    expect(find.text('Data and Storage'), findsOneWidget);

    restoreDone.complete();
    await pumpFrames(tester);

    expect(find.text('Restoring backup data...'), findsNothing);
    expect(find.text('Success restore backup'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await pumpFrames(tester);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Data and Storage'), findsNothing);
  });

  group('restore and restart (#296)', () {
    late Completer<void> restoreDone;
    late int starts;

    /// Opens the screen and starts a restore that waits for [restoreDone].
    /// Returns the function that leaves the screen.
    Future<VoidCallback> startRestore(WidgetTester tester) async {
      starts = 0;
      restoreDone = Completer<void>();
      backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
      await cubit.refreshListBackup();
      when(
        () => restoreDatabaseUseCase.execute(data: any(named: 'data')),
      ).thenAnswer((_) => restoreDone.future);
      final leave = await pumpScreenOnRoute(tester, onStart: () => starts++);
      await tester.tap(find.byIcon(Icons.more_vert));
      await pumpFrames(tester);
      await tester.tap(find.text('Restore'));
      await pumpFrames(tester);
      expect(find.text('Restoring backup data...'), findsOneWidget);
      expect(starts, 1);
      return leave;
    }

    testWidgets('a restore restarts the app once', (tester) async {
      await startRestore(tester);

      restoreDone.complete();
      await pumpFrames(tester);

      expect(starts, 2);
    });

    testWidgets('leaving during a restore still restarts the app', (
      tester,
    ) async {
      final leave = await startRestore(tester);
      leave();
      await pumpFrames(tester);
      expect(find.text('Data and Storage'), findsNothing);

      restoreDone.complete();
      await pumpFrames(tester);

      expect(starts, 2);
    });

    testWidgets('a restore that fails after leaving says so', (tester) async {
      final leave = await startRestore(tester);
      leave();
      await pumpFrames(tester);
      expect(find.text('Data and Storage'), findsNothing);

      restoreDone.completeError(Exception('corrupt backup'));
      await pumpFrames(tester);

      expect(find.text('Failed restore backup'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
      expect(starts, 1);
    });

    testWidgets('a refused second restore says why', (tester) async {
      await startRestore(tester);

      restoreDone.completeError(const RestoreRunningException());
      await pumpFrames(tester);

      expect(find.text('A restore is already running'), findsOneWidget);
      expect(find.text('Failed restore backup'), findsNothing);
      expect(starts, 1);
    });
  });

  testWidgets('restore failure shows failure snackbar and clears the indicator', (
    tester,
  ) async {
    backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
    await cubit.refreshListBackup();
    when(
      () => restoreDatabaseUseCase.execute(data: any(named: 'data')),
    ).thenThrow(Exception('corrupt backup'));
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester);
    await tester.tap(find.text('Restore'));
    await pumpFrames(tester);

    expect(find.text('Failed restore backup'), findsOneWidget);
    expect(find.text('Success restore backup'), findsNothing);
    expect(find.text('Restoring backup data...'), findsNothing);
  });

  testWidgets('backup-now failure shows failure snackbar, not success', (
    tester,
  ) async {
    when(() => backupDatabaseUseCase.execute()).thenThrow(Exception('locked'));
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.add));
    await pumpFrames(tester);
    await tester.tap(find.text('From Database'));
    await pumpFrames(tester);

    expect(find.text('Failed adding backup'), findsOneWidget);
    expect(find.text('Success adding backup'), findsNothing);
  });

  testWidgets('external-import failure shows failure snackbar', (tester) async {
    final mockDir = _MockDirectory();
    final mockFile = _MockFile();
    when(() => getBackupPathUseCase.backupPath).thenReturn(mockDir);
    when(() => mockDir.childFile(any())).thenReturn(mockFile);
    when(() => mockFile.writeAsBytes(any())).thenThrow(Exception('locked'));
    when(
      () => filePickerUseCase.execute(
        allowedExtensions: any(named: 'allowedExtensions'),
      ),
    ).thenAnswer((_) async => Uint8List.fromList([1]));
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.add));
    await pumpFrames(tester);
    await tester.tap(find.text('From File'));
    await pumpFrames(tester);

    expect(find.text('Failed adding backup'), findsOneWidget);
    expect(find.text('Success adding backup'), findsNothing);
  });

  testWidgets('file picker failure shows failure snackbar (#263)', (
    tester,
  ) async {
    when(
      () => filePickerUseCase.execute(
        allowedExtensions: any(named: 'allowedExtensions'),
      ),
    ).thenAnswer((_) async => throw Exception('picker failed'));
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.add));
    await pumpFrames(tester);
    await tester.tap(find.text('From File'));
    await pumpFrames(tester);

    expect(find.text('Failed adding backup'), findsOneWidget);
  });

  testWidgets('delete failure shows failure snackbar (#221)', (tester) async {
    final file = backupDir.childFile('1000.sqlite');
    file.writeAsStringSync('backup');
    await cubit.refreshListBackup();
    // The row is listed, but the file vanishes before the delete runs:
    // file.delete() throws and the snackbar must report it.
    file.deleteSync();
    await pumpScreenOnRoute(tester, onDeleteBackupConfirmation: () async => true);

    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester);
    await tester.tap(find.text('Delete'));
    await pumpFrames(tester);

    expect(find.text('Failed delete backup'), findsOneWidget);
    expect(find.text('Success delete backup'), findsNothing);
  });

  testWidgets('share failure shows failure snackbar (#221)', (tester) async {
    final file = backupDir.childFile('1001.sqlite');
    file.writeAsStringSync('backup');
    await cubit.refreshListBackup();
    // readAsBytes (inside the new try) throws for the vanished file —
    // SharePlus itself stays untouched.
    file.deleteSync();
    await pumpScreenOnRoute(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester);
    await tester.tap(find.text('Share'));
    await pumpFrames(tester);

    expect(find.text('Failed share backup database'), findsOneWidget);
    expect(find.text('Success share backup database'), findsNothing);
  });

  testWidgets('save failure shows failure snackbar (#221)', (tester) async {
    backupDir.childFile('1002.sqlite').writeAsStringSync('backup');
    await cubit.refreshListBackup();
    when(
      () => fileSaverUseCase.execute(
        filename: any(named: 'filename'),
        data: any(named: 'data'),
      ),
    ).thenThrow(Exception('saver failed'));
    await pumpScreenOnRoute(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await pumpFrames(tester);
    await tester.tap(find.text('Save to File'));
    await pumpFrames(tester);

    expect(find.text('Failed save backup to file'), findsOneWidget);
    expect(find.text('Success save backup to file'), findsNothing);
  });

  for (final (name, saved, shown, hidden) in const [
    (
      'cancelled save shows cancel, not success',
      false,
      'Cancel save backup to file',
      'Success save backup to file',
    ),
    (
      'finished save shows success',
      true,
      'Success save backup to file',
      'Cancel save backup to file',
    ),
  ]) {
    testWidgets(name, (tester) async {
      backupDir.childFile('1003.sqlite').writeAsStringSync('backup');
      await cubit.refreshListBackup();
      when(
        () => fileSaverUseCase.execute(
          filename: any(named: 'filename'),
          data: any(named: 'data'),
        ),
      ).thenAnswer((_) async => saved);
      await pumpScreenOnRoute(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await pumpFrames(tester);
      await tester.tap(find.text('Save to File'));
      await pumpFrames(tester);

      expect(find.text(shown), findsOneWidget);
      expect(find.text(hidden), findsNothing);
    });
  }

  for (final answer in [true, false, null]) {
    testWidgets('clear image cache with confirmation answer $answer', (
      tester,
    ) async {
      when(() => imageCacheManager.emptyCache()).thenAnswer((_) async {});
      var asked = 0;
      await pumpScreen(
        tester,
        onClearImageCacheConfirmation: () async {
          asked++;
          return answer;
        },
      );

      await tester.tap(find.byTooltip('Clear image cache'));
      await pumpFrames(tester);

      expect(asked, 1);
      if (answer == true) {
        verify(() => imageCacheManager.emptyCache()).called(1);
      } else {
        verifyNever(() => imageCacheManager.emptyCache());
      }
      verifyNever(() => clearImageStorageUseCase.execute());
    });

    testWidgets('delete image storage with confirmation answer $answer', (
      tester,
    ) async {
      when(() => clearImageStorageUseCase.execute()).thenAnswer((_) async {});
      var asked = 0;
      await pumpScreen(
        tester,
        onClearImageStorageConfirmation: () async {
          asked++;
          return answer;
        },
      );

      await tester.tap(find.byTooltip('Delete image storage'));
      await pumpFrames(tester);

      expect(asked, 1);
      if (answer == true) {
        verify(() => clearImageStorageUseCase.execute()).called(1);
      } else {
        verifyNever(() => clearImageStorageUseCase.execute());
      }
      verifyNever(() => imageCacheManager.emptyCache());
    });
  }

  testWidgets('refresh image storage syncs without confirmation', (
    tester,
  ) async {
    when(() => syncImageStorageUseCase.execute()).thenAnswer((_) async {});
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Refresh image storage'));
    await pumpFrames(tester);

    verify(() => syncImageStorageUseCase.execute()).called(1);
    verifyNever(() => clearImageStorageUseCase.execute());
  });

  group('the windows of the app do not lock it (#301)', () {
    testWidgets('share a backup', (tester) async {
      final calls = <bool>[];
      // SharePlus reads the platform once, on its first use.
      final original = SharePlatform.instance;
      SharePlatform.instance = _FakeSharePlatform(
        () => calls.add(runOwnWindowUseCase.isOpen),
      );
      addTearDown(() => SharePlatform.instance = original);
      backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
      await cubit.refreshListBackup();
      await pumpScreenOnRoute(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await pumpFrames(tester);
      await tester.tap(find.text('Share'));
      await pumpFrames(tester);

      expect(calls, [true]);
      expect(find.text('Success share backup database'), findsOneWidget);
    });

    testWidgets('save a backup', (tester) async {
      final calls = <bool>[];
      when(
        () => fileSaverUseCase.execute(
          filename: any(named: 'filename'),
          data: any(named: 'data'),
        ),
      ).thenAnswer((_) async {
        calls.add(runOwnWindowUseCase.isOpen);
        return true;
      });
      backupDir.childFile('1000.sqlite').writeAsStringSync('backup');
      await cubit.refreshListBackup();
      await pumpScreenOnRoute(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await pumpFrames(tester);
      await tester.tap(find.text('Save to File'));
      await pumpFrames(tester);

      expect(calls, [true]);
    });

    testWidgets('add a backup from a file', (tester) async {
      final calls = <bool>[];
      when(
        () => filePickerUseCase.execute(
          allowedExtensions: any(named: 'allowedExtensions'),
        ),
      ).thenAnswer((_) async {
        calls.add(runOwnWindowUseCase.isOpen);
        return null;
      });
      await pumpScreen(tester);

      await tester.tap(find.byIcon(Icons.add));
      await pumpFrames(tester);
      await tester.tap(find.text('From File'));
      await pumpFrames(tester);

      expect(calls, [true]);
    });
  });

  testWidgets('an import during a backup says one is already running', (
    tester,
  ) async {
    final picked = Completer<Uint8List?>();
    final dump = Completer<Uint8List>();
    when(
      () => filePickerUseCase.execute(
        allowedExtensions: any(named: 'allowedExtensions'),
      ),
    ).thenAnswer((_) => picked.future);
    when(
      () => backupDatabaseUseCase.execute(),
    ).thenAnswer((_) => dump.future);
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.add));
    await pumpFrames(tester);
    await tester.tap(find.text('From File'));
    await pumpFrames(tester);
    final backup = cubit.addBackupFromDatabase();
    await pumpFrames(tester);
    picked.complete(Uint8List.fromList([1]));
    await pumpFrames(tester);

    expect(find.text('A backup is already running'), findsOneWidget);

    dump.complete(Uint8List.fromList([2]));
    await backup;
    await pumpFrames(tester);
  });

  testWidgets('leaving during a storage refresh is safe', (tester) async {
    final sync = Completer<void>();
    when(() => syncImageStorageUseCase.execute()).thenAnswer((_) => sync.future);
    await pumpScreen(tester);

    await tester.tap(find.byTooltip('Refresh image storage'));
    await pumpFrames(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    sync.complete();
    await pumpFrames(tester);

    expect(tester.takeException(), isNull);
  });

  group('the image rows (#372)', () {
    testWidgets('show that the size loads, then the size', (tester) async {
      final size = Completer<int>();
      await pumpScreen(tester, onReadSize: () => size.future);
      expect(find.text('Calculating size…'), findsNWidgets(2));

      size.complete(2048);
      await pumpFrames(tester);
      expect(find.text('Size: 2.00 Kb'), findsNWidgets(2));
      expect(find.textContaining('null'), findsNothing);
    });

    testWidgets('say when the size is unknown', (tester) async {
      await pumpScreen(
        tester,
        onReadSize: () async => throw Exception('no access'),
      );

      expect(find.text('Size unknown'), findsNWidgets(2));
    });

    const storage = ['Refresh image storage', 'Delete image storage'];
    for (final (tooltip, row) in [
      ('Clear image cache', ['Clear image cache']),
      for (final tooltip in storage) (tooltip, storage),
    ]) {
      late int runs;
      late int reads;

      Future<void> pumpRows(
        WidgetTester tester, {
        required Future<void> Function() onRun,
      }) {
        runs = 0;
        reads = 0;
        Future<void> run(Invocation _) {
          runs++;
          return onRun();
        }

        when(() => imageCacheManager.emptyCache()).thenAnswer(run);
        when(() => syncImageStorageUseCase.execute()).thenAnswer(run);
        when(() => clearImageStorageUseCase.execute()).thenAnswer(run);
        return pumpScreen(
          tester,
          onClearImageCacheConfirmation: () async => true,
          onClearImageStorageConfirmation: () async => true,
          onReadSize: () async {
            reads++;
            return 0;
          },
        );
      }

      testWidgets('$tooltip: one action at a time', (tester) async {
        final done = Completer<void>();
        await pumpRows(tester, onRun: () => done.future);
        expect(reads, 2);

        await tester.tap(find.byTooltip(tooltip));
        await pumpFrames(tester);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        for (final other in row) {
          await tester.tap(find.byTooltip(other));
        }
        await pumpFrames(tester);
        expect(runs, 1);

        done.complete();
        await pumpFrames(tester);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        // Only the row of the action reads its size again.
        expect(reads, 3);
      });

      testWidgets('$tooltip: a failure is shown', (tester) async {
        await pumpRows(tester, onRun: () async => throw Exception('disk'));

        await tester.tap(find.byTooltip(tooltip));
        await pumpFrames(tester);
        expect(find.text('Failed to ${tooltip.toLowerCase()}'), findsOneWidget);

        await tester.tap(find.byTooltip(tooltip));
        await pumpFrames(tester);
        expect(runs, 2);
      });
    }
  });
}
