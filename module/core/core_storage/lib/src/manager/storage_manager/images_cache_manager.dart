import 'dart:async';

import 'package:core_analytics/core_analytics.dart';
import 'package:core_network/core_network.dart' show HttpStatusException;
import 'package:file/file.dart' show File, FileSystemException;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:manga_service_drift/manga_service_drift.dart';

import '../custom_cache_manager/custom_cache_manager.dart';
import 'file_service/custom_file_service.dart';

class ImagesCacheManager extends CustomCacheManager with ImageCacheManager {
  final FileDao _fileDao;
  final LogBox _logbox;

  /// [fileSystem] overrides where cached files live, and [repo] overrides
  /// where cache metadata is stored. Injecting them in tests avoids
  /// flutter_cache_manager's defaults — [IOFileSystem]'s constructor and
  /// [CustomCacheStore]'s eager `repo.open()` both hit platform channels
  /// unavailable in unit tests. [fileSystem] is also the seam for a
  /// persistent web file system (see CLAUDE.md: image-cache persistence on
  /// web).
  ImagesCacheManager({
    required CustomFileService fileService,
    required FileDao fileDao,
    required LogBox logBox,
    FileSystem? fileSystem,
    CacheInfoRepository? repo,
  }) : this._(
         config: buildConfig(
           fileService: fileService,
           fileSystem: fileSystem,
           repo: repo,
         ),
         fileDao: fileDao,
         logBox: logBox,
       );

  ImagesCacheManager._({
    required Config config,
    required FileDao fileDao,
    required LogBox logBox,
  }) : _fileDao = fileDao,
       _logbox = logBox,
       super(
         config,
         rescueEvictedFile: (object, file) async {
           await fileDao.addFromFile(webUrl: object.url, file: file);
         },
       );

  /// Builds the image cache's [Config]. The given [fileService] is always
  /// wrapped with [CustomFileService.withRejectHtml], so an HTML body (a bot
  /// challenge or Cloudflare page) falls back to the webview (or fails, for
  /// MangaDex) instead of being cached as an image, whatever service the caller
  /// hands in (issues #207, #205).
  ///
  /// Config's named params are non-nullable in its factory signature, so a
  /// nullable override must be forwarded by omission, not by passing null.
  @visibleForTesting
  static Config buildConfig({
    required CustomFileService fileService,
    FileSystem? fileSystem,
    CacheInfoRepository? repo,
  }) {
    final guarded = fileService.withRejectHtml();
    if (fileSystem != null && repo != null) {
      return Config(
        'image',
        fileService: guarded,
        fileSystem: fileSystem,
        repo: repo,
      );
    }
    if (fileSystem != null) {
      return Config('image', fileService: guarded, fileSystem: fileSystem);
    }
    if (repo != null) {
      return Config('image', fileService: guarded, repo: repo);
    }
    return Config('image', fileService: guarded);
  }

  /// Resolves [url] against the app database. An empty result is a clean
  /// miss and resolves to `null` — the file was simply never persisted —
  /// so callers fall back to the cache without logging an error
  /// (issue #131; previously `results.first` threw on every miss and the
  /// catch-all logged a full error + stack trace). Only genuine failures
  /// (a database error, or a persisted row whose file is gone) reject.
  Future<File?> getFromDatabase({required String url}) async {
    final results = await _fileDao.search(webUrls: [url]);
    if (results.isEmpty) return null;
    return _fileDao.file(results.first);
  }

  /// Keeps [url] in the image storage and drops its cache copy (#321).
  ///
  /// Does nothing if the page is already stored. A stored row whose file is
  /// gone counts as not stored: [FileDao.file] deletes the row before throwing
  /// [FileSystemException], so the page is loaded again. A failed copy leaves
  /// no row and no half file ([FileDao.addFromFile] cleans up) and keeps the
  /// cache copy.
  Future<void> save(String url) async {
    try {
      if (await getFromDatabase(url: url) != null) return;
    } on FileSystemException {
      // The stored file vanished; its row is already gone.
    }

    final file = await super.getSingleFile(url);
    await _fileDao.addFromFile(webUrl: url, file: file);
    await super.removeFile(url);
  }

  /// Drops the cache copy of [url], so that the next load gets a new one: the
  /// copy can be damaged.
  ///
  /// A page of a downloaded chapter stays in the image storage (#321): its
  /// stored copy is replaced only after a new one is loaded. Without a
  /// connection this throws and keeps the stored copy. It also throws when the
  /// server refuses the address (4xx), but then it deletes the stored copy: the
  /// chapter is not downloaded any more, and Download gets new addresses. After
  /// 408 (timeout) and 429 (too many requests) a later try can work, so they
  /// keep the stored copy (#353).
  Future<void> refresh(String url) async {
    await super.removeFile(url);
    final rows = await _fileDao.search(webUrls: [url]);
    if (rows.isEmpty) return;

    final File file;
    try {
      file = await super.getSingleFile(url);
    } on HttpStatusException catch (e) {
      final canWorkLater = e.statusCode == 408 || e.statusCode == 429;
      if (e.statusCode >= 400 && e.statusCode < 500 && !canWorkLater) {
        await _deleteFiles(await _fileDao.remove(webUrls: [url]));
      }
      rethrow;
    }

    await _fileDao.addFromFile(webUrl: url, file: file);
    await _deleteFiles(rows);
    await super.removeFile(url);
  }

  Future<void> _deleteFiles(List<FileDrift> rows) async {
    for (final row in rows) {
      try {
        await (await _fileDao.file(row, checkFile: false)).delete();
      } on FileSystemException catch (_) {}
    }
  }

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    final controller = StreamController<FileResponse>();

    getFromDatabase(url: url)
        .then((file) {
          if (file == null) {
            // Clean miss (issue #131): fall back to the cache without an
            // error log — an empty database is the expected first view.
            _logbox.log(
              'Using file from cache',
              name: runtimeType.toString(),
              extra: {
                'url': url,
                'key': key,
                'headers': headers,
                'withProgress': withProgress,
              },
            );

            return controller.addStream(
              super.getFileStream(
                url,
                key: key,
                headers: headers,
                withProgress: withProgress,
              ),
            );
          }

          controller.add(
            FileInfo(
              file,
              FileSource.Cache,
              DateTime.now().add(Duration(days: 1)),
              url,
            ),
          );

          _logbox.log(
            'Using file from database',
            name: runtimeType.toString(),
            extra: {
              'url': url,
              'key': key,
              'headers': headers,
              'withProgress': withProgress,
            },
          );

          return Future<void>.value();
        })
        .onError((e, st) {
          _logbox.log(
            'Using file from cache',
            name: runtimeType.toString(),
            extra: {
              'url': url,
              'key': key,
              'headers': headers,
              'withProgress': withProgress,
            },
            error: e,
            stackTrace: st,
          );

          return controller.addStream(
            super.getFileStream(
              url,
              key: key,
              headers: headers,
              withProgress: withProgress,
            ),
          );
        })
        .whenComplete(() => controller.close());

    return controller.stream;
  }

  @override
  Future<File> getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) async {
    final File? file;
    try {
      file = await getFromDatabase(url: url);
    } catch (e, st) {
      // A real lookup failure (e.g. a persisted row whose file vanished):
      // keep the error + stack trace and fall back to the cache.
      _logbox.log(
        'Using file from cache',
        name: runtimeType.toString(),
        extra: {'url': url, 'key': key, 'headers': headers},
        error: e,
        stackTrace: st,
      );

      return super.getSingleFile(url, key: key, headers: headers);
    }

    if (file == null) {
      // Clean miss (issue #131): fall back to the cache without an error
      // log.
      _logbox.log(
        'Using file from cache',
        name: runtimeType.toString(),
        extra: {'url': url, 'key': key, 'headers': headers},
      );

      return super.getSingleFile(url, key: key, headers: headers);
    }

    _logbox.log(
      'Using file from database',
      name: runtimeType.toString(),
      extra: {'url': url, 'key': key, 'headers': headers},
    );
    return file;
  }
}
