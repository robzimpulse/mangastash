import 'dart:convert';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/manga_service_drift.dart';
import 'package:manga_service_drift/src/database/memory_executor.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockPathProviderPlatform extends PathProviderPlatform with MockPlatformInterfaceMixin {
  final String path;
  MockPathProviderPlatform(this.path);

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class MockFile extends Mock implements File {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  
  late AppDatabase db;
  late FileDao dao;
  late FileSystem fs;

  setUp(() async {
    fs = const LocalFileSystem();
    final tempDir = await fs.systemTempDirectory.createTemp('mock_support_dir');
    PathProviderPlatform.instance = MockPathProviderPlatform(tempDir.path);
    db = AppDatabase(executor: MemoryExecutor());
    dao = FileDao(db);
    
    // Create the AppDatabase directory to prevent OS Error: No such file or directory inside FileDao.directory()
    await (await db.databaseDirectory()).create(recursive: true);
  });

  tearDown(() => db.close());

  group('File Dao Test', () {
    test('addFromFile, file, and search', () async {
      // Create mock file
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image.png');
      await input.writeAsBytes(utf8.encode('mock_image_data'));

      final added = await dao.addFromFile(
        webUrl: 'http://test.com/image.png',
        file: input,
      );

      final searchResult = await dao.search(webUrls: ['http://test.com/image.png']);
      expect(searchResult.length, 1);
      final retrievedFileRecord = searchResult.first;
      expect(retrievedFileRecord.id, added.id);
      
      // Test `file()` checks file existence
      final loadedFile = await dao.file(retrievedFileRecord, checkFile: true);
      expect(await loadedFile.exists(), isTrue);
      expect(await loadedFile.readAsString(), 'mock_image_data');

      // Test searching by id
      final searchById = await dao.search(ids: [added.id]);
      expect(searchById.length, 1);
      
      // Test searching by relativePath
      final searchByPath = await dao.search(relativePaths: [added.relativePath]);
      expect(searchByPath.length, 1);
    });

    test('file throws FileSystemException when not exists and checkFile true', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image2.png');
      await input.writeAsBytes(utf8.encode('data'));

      final added = await dao.addFromFile(
        webUrl: 'http://test.com/image2.png',
        file: input,
      );
      
      // Manually delete the saved file from memory system
      final directory = await dao.directory();
      final destination = directory.childFile(added.relativePath);
      await destination.delete();

      try {
        await dao.file(added, checkFile: true);
        fail('Should throw exception');
      } on FileSystemException catch (e) {
        expect(e.message, contains('File not found'));
      }
      
      // It should also remove the record from DB
      final searchResult = await dao.search(ids: [added.id]);
      expect(searchResult.isEmpty, isTrue);
    });

    test('sync cleans orphaned db records and orphaned files', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image3.png');
      await input.writeAsBytes(utf8.encode('data'));

      // 1. Add valid
      final addedValid = await dao.addFromFile(
        webUrl: 'http://test.com/image3.png',
        file: input,
      );
      
      // 2. Add orphaned db record
      final addedOrphan = await dao.addFromFile(
        webUrl: 'http://test.com/image4.png',
        file: input,
      );
      final destOrphan = (await dao.directory()).childFile(addedOrphan.relativePath);
      await destOrphan.delete(); // Make file missing
      
      // 3. Add orphaned file
      final dir = await dao.directory();
      final orphanFile = dir.childFile('unknown.png');
      await orphanFile.writeAsBytes(utf8.encode('unknown'));
      expect(await orphanFile.exists(), isTrue);

      await dao.sync();

      // Ensure valid record is kept
      expect((await dao.search(ids: [addedValid.id])).length, 1);
      
      // Ensure orphaned db record is gone
      expect((await dao.search(ids: [addedOrphan.id])).isEmpty, isTrue);

      // Ensure orphaned file is gone
      expect(await orphanFile.exists(), isFalse);
    });

    test('sync keeps a file saved without extension', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('page');
      await input.writeAsBytes(utf8.encode('data'));

      final added = await dao.addFromFile(
        webUrl: 'http://test.com/page',
        file: input,
      );
      expect(added.relativePath, isNot(contains('.')));

      await dao.sync();

      expect((await dao.search(ids: [added.id])).length, 1);
      expect(await (await dao.file(added)).exists(), isTrue);
    });

    test('clear deletes every row and file', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image.png');
      await input.writeAsBytes(utf8.encode('data'));
      final urls = ['http://test.com/a.png', 'http://test.com/b.png'];
      for (final url in urls) {
        await dao.addFromFile(webUrl: url, file: input);
      }

      await dao.clear();

      expect(await dao.search(webUrls: urls), isEmpty);
      expect(await (await dao.directory()).list().toList(), isEmpty);
    });

    test('clear continues when one entry cannot be deleted', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image.png');
      await input.writeAsBytes(utf8.encode('data'));
      const url = 'http://test.com/a.png';
      final added = await dao.addFromFile(webUrl: url, file: input);
      final directory = await dao.directory();
      // A non-recursive delete of a non-empty folder throws.
      final blocked = directory.childDirectory('blocked');
      await blocked.childFile('child').create(recursive: true);

      await dao.clear();

      expect(await dao.search(webUrls: [url]), isEmpty);
      expect(
        await directory.childFile(added.relativePath).exists(),
        isFalse,
      );
      expect(await blocked.exists(), isTrue);
    });

    test('sync continues when one entry cannot be deleted', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image.png');
      await input.writeAsBytes(utf8.encode('data'));
      final stale = await dao.addFromFile(
        webUrl: 'http://test.com/a.png',
        file: input,
      );
      final directory = await dao.directory();
      await directory.childFile(stale.relativePath).delete();
      // A non-recursive delete of a non-empty folder throws. The listing order
      // is not defined, so put orphans on both sides of the blocked entry.
      final blocked = directory.childDirectory('blocked');
      await blocked.childFile('child').create(recursive: true);
      final orphans = [
        for (final name in ['a.png', 'z.png']) directory.childFile(name),
      ];
      for (final orphan in orphans) {
        await orphan.create();
      }

      await dao.sync();

      expect(await dao.search(ids: [stale.id]), isEmpty);
      for (final orphan in orphans) {
        expect(await orphan.exists(), isFalse);
      }
      expect(await blocked.exists(), isTrue);
    });

    test('remove', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image_del.png');
      await input.writeAsBytes(utf8.encode('data'));

      final added = await dao.addFromFile(
        webUrl: 'http://test.com/image_del.png',
        file: input,
      );

      final returned = await dao.remove(ids: [added.id]);
      expect(returned.length, 1);
      expect(returned.first.id, added.id);
      
      final searchResult = await dao.search(ids: [added.id]);
      expect(searchResult.isEmpty, isTrue);
    });

    // Seeds [count] rows without a file, with one insert each in a batch.
    Future<List<String>> seedRows(int count) async {
      final urls = [for (var i = 0; i < count; i++) 'http://test.com/$i.png'];
      await db.batch((b) {
        b.insertAll(db.fileTables, [
          for (final (i, url) in urls.indexed)
            FileTablesCompanion.insert(
              webUrl: url,
              relativePath: 'missing_$i.png',
            ),
        ]);
      });
      return urls;
    }

    test('sync handles 1,000 files', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_in');
      final input = tempDir.childFile('image.png');
      await input.writeAsBytes(utf8.encode('data'));
      final good = await dao.addFromFile(
        webUrl: 'http://test.com/good.png',
        file: input,
      );
      await seedRows(1000);
      final directory = await dao.directory();
      for (var i = 0; i < 1000; i++) {
        directory.childFile('orphan_$i.png').createSync();
      }

      await dao.sync();

      final rows = await db.select(db.fileTables).get();
      expect(rows.map((e) => e.id), [good.id]);
      final files = await directory.list().toList();
      expect(files.map((e) => e.basename), [good.relativePath]);
    });

    test('remove takes more than 450 addresses', () async {
      final urls = await seedRows(1000);

      final removed = await dao.remove(webUrls: urls);

      expect(removed.map((e) => e.webUrl), unorderedEquals(urls));
      expect(await db.select(db.fileTables).get(), isEmpty);
    });

    test('addFromFile flushes the copy before the row inserts', () async {
      final tempDir = await fs.systemTempDirectory.createTemp('test_flush');
      final input = tempDir.childFile('big.png');
      final bytes = List<int>.generate(1024 * 1024, (i) => i % 251);
      await input.writeAsBytes(bytes, flush: true);

      final added = await dao.addFromFile(
        webUrl: 'http://test.com/big.png',
        file: input,
      );

      final loaded = await dao.file(added, checkFile: true);
      expect(await loaded.readAsBytes(), bytes);
    });

    test('addFromFile deletes the destination when the copy fails', () async {
      final mockFile = MockFile();
      when(() => mockFile.path).thenReturn('/tmp/input.png');
      when(() => mockFile.fileSystem).thenReturn(fs);
      when(() => mockFile.openRead()).thenThrow(Exception('read failed'));

      await expectLater(
        dao.addFromFile(webUrl: 'http://test.com/fail.png', file: mockFile),
        throwsA(isA<Exception>()),
      );

      expect(await dao.search(webUrls: ['http://test.com/fail.png']), isEmpty);

      final directory = await dao.directory();
      expect(await directory.list().toList(), isEmpty);
    });

    test('addFromFile closes the sink and deletes the partial copy when the '
        'source stream errors mid-copy', () async {
      final mockFile = MockFile();
      when(() => mockFile.path).thenReturn('/tmp/input.png');
      when(() => mockFile.fileSystem).thenReturn(fs);
      when(() => mockFile.openRead()).thenAnswer(
        (_) async* {
          yield [1, 2, 3];
          throw Exception('stream failed mid-copy');
        },
      );

      await expectLater(
        dao.addFromFile(webUrl: 'http://test.com/fail-mid.png', file: mockFile),
        throwsA(isA<Exception>()),
      );

      expect(await dao.search(webUrls: ['http://test.com/fail-mid.png']), isEmpty);

      final directory = await dao.directory();
      expect(await directory.list().toList(), isEmpty);
    });
  });
}
