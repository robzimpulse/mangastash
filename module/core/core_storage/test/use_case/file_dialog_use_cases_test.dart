/// Tests for the file dialog use cases: a cancelled dialog must be told apart
/// from a finished one, and no storage permission may be requested. No
/// permission channel is mocked, so such a request fails the test.
import 'package:core_storage/core_storage.dart';
import 'package:file/memory.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockGetRootPathUseCase extends Mock implements GetRootPathUseCase {}

/// Records the arguments of the dialogs and returns the prepared results.
class _FakeFilePicker extends FilePicker {
  String? savedPath;
  FilePickerResult? picked;

  String? fileName;
  FileType? type;
  List<String>? allowedExtensions;
  Uint8List? bytes;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    this.fileName = fileName;
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    this.bytes = bytes;
    return savedPath;
  }

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    return picked;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeFilePicker picker;
  late _MockGetRootPathUseCase getRootPathUseCase;

  setUp(() {
    picker = _FakeFilePicker();
    FilePicker.platform = picker;
    getRootPathUseCase = _MockGetRootPathUseCase();
    when(
      () => getRootPathUseCase.rootPath,
    ).thenReturn(MemoryFileSystem().directory('/root'));
  });

  group('FileSaverUseCase', () {
    final data = Uint8List.fromList([1, 2, 3]);

    test('returns true when the file was saved', () async {
      picker.savedPath = '/chosen/backup.sqlite';
      final useCase = FileSaverUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(
        await useCase.execute(filename: 'backup.sqlite', data: data),
        isTrue,
      );
      expect(picker.fileName, 'backup.sqlite');
      expect(picker.bytes, data);
      expect(picker.type, FileType.custom);
      expect(picker.allowedExtensions, ['sqlite']);
    });

    test('returns false when the dialog was cancelled', () async {
      final useCase = FileSaverUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(data: data), isFalse);
    });

    test('returns true on web, where the path is always null', () async {
      final useCase = FileSaverUseCase(
        getRootPathUseCase: getRootPathUseCase,
        isWeb: true,
      );

      expect(await useCase.execute(data: data), isTrue);
    });
  });

  group('FilePickerUseCase', () {
    /// A picked file called [name] with the bytes 1, 2 and 3.
    FilePickerResult pickedFile(String name) => FilePickerResult([
      PlatformFile(
        name: name,
        size: 3,
        readStream: Stream.fromIterable([
          [1, 2],
          [3],
        ]),
      ),
    ]);

    /// Runs the rest of the test as [platform].
    void usePlatform(TargetPlatform platform) {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }

    test('returns the bytes of the picked file', () async {
      usePlatform(TargetPlatform.android);
      picker.picked = pickedFile('backup.sqlite');
      final useCase = FilePickerUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(allowedExtensions: ['sqlite']), [1, 2, 3]);
      expect(picker.type, FileType.custom);
      expect(picker.allowedExtensions, ['sqlite']);
    });

    test('accepts a name without an extension on Android', () async {
      usePlatform(TargetPlatform.android);
      picker.picked = pickedFile('document:42');
      final useCase = FilePickerUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(allowedExtensions: ['sqlite']), [1, 2, 3]);
    });

    test('shows all files on iOS', () async {
      usePlatform(TargetPlatform.iOS);
      picker.picked = pickedFile('Backup.SQLite');
      final useCase = FilePickerUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(allowedExtensions: ['sqlite']), [1, 2, 3]);
      expect(picker.type, FileType.any);
      expect(picker.allowedExtensions, isNull);
    });

    for (final name in ['photo.png', 'sqlite']) {
      test('rejects $name on iOS', () async {
        usePlatform(TargetPlatform.iOS);
        picker.picked = pickedFile(name);
        final useCase = FilePickerUseCase(
          getRootPathUseCase: getRootPathUseCase,
        );

        await expectLater(
          useCase.execute(allowedExtensions: ['sqlite']),
          throwsFormatException,
        );
      });
    }

    test('returns null when the dialog was cancelled on iOS', () async {
      usePlatform(TargetPlatform.iOS);
      final useCase = FilePickerUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(allowedExtensions: ['sqlite']), isNull);
    });

    test('returns null when the dialog was cancelled', () async {
      final useCase = FilePickerUseCase(getRootPathUseCase: getRootPathUseCase);

      expect(await useCase.execute(allowedExtensions: ['sqlite']), isNull);
    });
  });
}
