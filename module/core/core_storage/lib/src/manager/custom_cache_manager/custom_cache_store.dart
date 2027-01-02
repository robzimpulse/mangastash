import 'dart:async';

import 'package:file/file.dart' show FileSystemException;
import 'package:flutter_cache_manager/file.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
// flutter_cache_manager does not export CacheStore; CustomCacheStore forks it.
// ignore: implementation_imports
import 'package:flutter_cache_manager/src/cache_store.dart';

/// Invoked before the scheduled cleanup deletes an evicted cache file, giving
/// caches a chance to persist its content elsewhere. Not invoked for
/// [CustomCacheStore.emptyCache] and [CustomCacheStore.removeCachedFile]:
/// there the caller wants the content gone (#259). Runs to completion
/// (failures are logged and swallowed) — the file is deleted afterwards either
/// way, so a failed rescue can never leak a file no index row points at.
typedef RescueEvictedFile = Future<void> Function(
  CacheObject object,
  File file,
);

class CustomCacheStore implements CacheStore {
  @override
  Duration cleanupRunMinInterval = const Duration(seconds: 10);

  final _futureCache = <String, Future<CacheObject?>>{};
  final _memCache = <String, CacheObject>{};

  Future<Set<String>> get keys async {
    final provider = await _cacheInfoRepository;
    final objects = await provider.getAllObjects();
    return {
      ...objects.map((e) => e.key).nonNulls,
      ..._futureCache.keys.nonNulls,
      ..._memCache.keys.nonNulls,
    };
  }

  @override
  FileSystem fileSystem;

  final Config _config;

  @override
  String get storeKey => _config.cacheKey;
  final Future<CacheInfoRepository> _cacheInfoRepository;

  int get _capacity => _config.maxNrOfCacheObjects;

  Duration get _maxAge => _config.stalePeriod;

  @override
  DateTime lastCleanupRun = DateTime.now();
  Timer? _scheduledCleanup;

  /// Completes when the last started cleanup or [emptyCache] has finished.
  /// Never fails.
  Future<void> _cleanup = Future.value();

  /// True while [emptyCache] waits for a running cleanup to stop.
  bool _stopCleanup = false;

  bool _disposed = false;

  final RescueEvictedFile? _rescueEvictedFile;

  CustomCacheStore(
    Config config, {
    this._rescueEvictedFile,
  }) : _config = config,
       fileSystem = config.fileSystem,
       _cacheInfoRepository = config.repo.open().then((value) => config.repo);

  @override
  Future<FileInfo?> getFile(String key, {bool ignoreMemCache = false}) async {
    final cacheObject = await retrieveCacheData(
      key,
      ignoreMemCache: ignoreMemCache,
    );
    if (cacheObject == null) {
      return null;
    }
    final file = await fileSystem.createFile(cacheObject.relativePath);
    cacheLogger.log(
      'CacheManager: Loaded $key from cache',
      CacheManagerLogLevel.verbose,
    );

    return FileInfo(
      file,
      FileSource.Cache,
      cacheObject.validTill,
      cacheObject.url,
    );
  }

  @override
  Future<void> putFile(CacheObject cacheObject) async {
    _memCache[cacheObject.key] = cacheObject;
    final dynamic out = await _updateCacheDataInDatabase(cacheObject);

    // We update the cache object with the id if returned by the repository
    if (out is CacheObject && out.id != null) {
      _memCache[cacheObject.key] = cacheObject.copyWith(id: out.id);
    }
  }

  @override
  Future<CacheObject?> retrieveCacheData(
    String key, {
    bool ignoreMemCache = false,
  }) async {
    if (!ignoreMemCache && _memCache.containsKey(key)) {
      if (await _fileExists(_memCache[key])) {
        return _memCache[key];
      }
    }
    if (!_futureCache.containsKey(key)) {
      _futureCache[key] = _loadFromDatabase(key).whenComplete(() {
        _futureCache.remove(key);
      });
    }
    return _futureCache[key];
  }

  /// Loads the cache entry for [key] from the repository, dropping it when
  /// the backing file vanished. Errors propagate to [retrieveCacheData]'s
  /// caller, and [retrieveCacheData] removes the `_futureCache` entry in
  /// `whenComplete` — a failed lookup is retryable instead of wedging the
  /// key forever. The raw `Completer` + `.then` this replaces had no error
  /// path: a repository failure never completed the future and never
  /// removed the entry, hanging every later lookup for that key (#219).
  Future<CacheObject?> _loadFromDatabase(String key) async {
    var cacheObject = await _getCacheDataFromDatabase(key);

    if (cacheObject?.id != null && !await _fileExists(cacheObject)) {
      if (!_disposed) {
        final provider = await _cacheInfoRepository;
        await provider.delete(cacheObject!.id!);
      }
      cacheObject = null;
    }

    if (cacheObject == null) {
      _memCache.remove(key);
    } else {
      _memCache[key] = cacheObject;
    }
    return cacheObject;
  }

  @override
  Future<FileInfo?> getFileFromMemory(String key) async {
    final cacheObject = _memCache[key];
    if (cacheObject == null) {
      return null;
    }
    final file = await fileSystem.createFile(cacheObject.relativePath);
    return FileInfo(
      file,
      FileSource.Cache,
      cacheObject.validTill,
      cacheObject.url,
    );
  }

  Future<bool> _fileExists(CacheObject? cacheObject) async {
    if (cacheObject == null) {
      return false;
    }
    final file = await fileSystem.createFile(cacheObject.relativePath);
    return file.exists();
  }

  Future<CacheObject?> _getCacheDataFromDatabase(String key) async {
    final provider = await _cacheInfoRepository;
    final data = await provider.get(key);
    if (await _fileExists(data) && !_disposed) {
      unawaited(
        _updateCacheDataInDatabase(data!).catchError((Object e) {
          cacheLogger.log(
            'CacheManager: Failed to update cache entry $key: $e',
            CacheManagerLogLevel.warning,
          );
        }),
      );
    }
    _scheduleCleanup();
    return data;
  }

  void _scheduleCleanup() {
    if (_disposed || _scheduledCleanup != null) {
      return;
    }
    _scheduledCleanup = Timer(cleanupRunMinInterval, () {
      _scheduledCleanup = null;
      _cleanup = _cleanup.then((_) => _cleanupCache()).catchError((Object e) {
        cacheLogger.log(
          'CacheManager: Failed to clean up the cache: $e',
          CacheManagerLogLevel.warning,
        );
      });
    });
  }

  Future<dynamic> _updateCacheDataInDatabase(CacheObject cacheObject) async {
    final provider = await _cacheInfoRepository;
    return provider.updateOrInsert(cacheObject);
  }

  /// Removes the objects over capacity and the old ones, one at a time: each
  /// rescue is a database transaction, and if all start at once, every other
  /// query of the app waits until the last one has finished (#359).
  Future<void> _cleanupCache() async {
    final toRemove = <int>[];
    final provider = await _cacheInfoRepository;
    final objects = [
      ...await provider.getObjectsOverCapacity(_capacity),
      ...await provider.getOldObjects(_maxAge),
    ];

    for (final cacheObject in objects) {
      if (_stopCleanup) break;
      await _removeCachedFile(cacheObject, toRemove, rescue: true);
    }
    await provider.deleteAll(toRemove);
  }

  /// Deletes every file and index row. A running cleanup stops after its
  /// current file, so it does not rescue what the caller wants gone (#359).
  @override
  Future<void> emptyCache() {
    _stopCleanup = true;
    final result = _cleanup.then((_) => _emptyCache());
    _cleanup = result.catchError((_) {});
    return result;
  }

  Future<void> _emptyCache() async {
    _stopCleanup = false;
    final provider = await _cacheInfoRepository;
    final toRemove = <int>[];
    final allObjects = await provider.getAllObjects();
    var futures = <Future>[];
    for (final cacheObject in allObjects) {
      futures.add(_removeCachedFile(cacheObject, toRemove));
    }
    await Future.wait(futures);
    await provider.deleteAll(toRemove);
  }

  @override
  void emptyMemoryCache() {
    _memCache.clear();
  }

  @override
  Future<void> removeCachedFile(CacheObject cacheObject) async {
    final provider = await _cacheInfoRepository;
    final toRemove = <int>[];
    await _removeCachedFile(cacheObject, toRemove);
    await provider.deleteAll(toRemove);
  }

  /// Deletes the file of [cacheObject] and adds its row id, if it has one, to
  /// [toRemove]. With [rescue], the rescue hook runs before the delete.
  Future<void> _removeCachedFile(
    CacheObject cacheObject,
    List<int> toRemove, {
    bool rescue = false,
  }) async {
    final id = cacheObject.id;
    if (id != null) {
      if (toRemove.contains(id)) return;
      toRemove.add(id);
    }

    // A pending lookup writes its result to _memCache, so it must finish
    // before the memory entry is removed. A failed one writes nothing, and its
    // caller gets the error.
    try {
      await _futureCache[cacheObject.key];
    } catch (_) {}
    _memCache.remove(cacheObject.key);

    final file = await fileSystem.createFile(cacheObject.relativePath);

    if (await file.exists()) {
      final rescueFile = _rescueEvictedFile;
      if (rescue && rescueFile != null) {
        try {
          await rescueFile(cacheObject, file);
        } catch (e) {
          cacheLogger.log(
            'CacheManager: Failed to rescue evicted file '
            '${cacheObject.relativePath}: $e',
            CacheManagerLogLevel.warning,
          );
        }
      }
      try {
        await file.delete();
      } on FileSystemException catch (e) {
        cacheLogger.log(
          'CacheManager: Failed to delete cached file '
          '${cacheObject.relativePath}: $e',
          CacheManagerLogLevel.warning,
        );
      }
    }
  }

  @override
  bool memoryCacheContainsKey(String key) {
    return _memCache.containsKey(key);
  }

  @override
  Future<void> dispose() async {
    // A pending cleanup timer would fire _cleanupCache against the closed
    // repository after this method returns (#219). The flag stops a lookup
    // that is still running from starting a new one, and a cleanup that
    // already runs must finish before the repository closes (#259).
    _disposed = true;
    _scheduledCleanup?.cancel();
    _scheduledCleanup = null;
    await _cleanup;
    final provider = await _cacheInfoRepository;
    await provider.close();
  }

  @override
  Future<int> getCacheSize() async {
    final provider = await _cacheInfoRepository;
    final allObjects = await provider.getAllObjects();
    int total = 0;
    for (var cacheObject in allObjects) {
      total += cacheObject.length ?? 0;
    }
    return total;
  }
}
