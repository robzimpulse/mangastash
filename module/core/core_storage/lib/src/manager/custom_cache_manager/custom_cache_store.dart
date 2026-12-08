import 'dart:async';

import 'package:file/file.dart' show FileSystemException;
import 'package:flutter_cache_manager/file.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
// flutter_cache_manager does not export CacheStore; CustomCacheStore forks it.
// ignore: implementation_imports
import 'package:flutter_cache_manager/src/cache_store.dart';

/// Invoked before an evicted cache file is deleted, giving caches a chance
/// to persist its content elsewhere. Runs to completion (failures are logged
/// and swallowed) — the file is deleted afterwards either way, so a failed
/// rescue can never leak a file no index row points at.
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
      final provider = await _cacheInfoRepository;
      await provider.delete(cacheObject!.id!);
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
    if (await _fileExists(data)) {
      _updateCacheDataInDatabase(data!);
    }
    _scheduleCleanup();
    return data;
  }

  void _scheduleCleanup() {
    if (_scheduledCleanup != null) {
      return;
    }
    _scheduledCleanup = Timer(cleanupRunMinInterval, () {
      _scheduledCleanup = null;
      _cleanupCache();
    });
  }

  Future<dynamic> _updateCacheDataInDatabase(CacheObject cacheObject) async {
    final provider = await _cacheInfoRepository;
    return provider.updateOrInsert(cacheObject);
  }

  Future<void> _cleanupCache() async {
    final toRemove = <int>[];
    final provider = await _cacheInfoRepository;
    final futures = <Future<void>>[];

    final overCapacity = await provider.getObjectsOverCapacity(_capacity);
    for (final cacheObject in overCapacity) {
      futures.add(_removeCachedFile(cacheObject, toRemove));
    }

    final oldObjects = await provider.getOldObjects(_maxAge);
    for (final cacheObject in oldObjects) {
      futures.add(_removeCachedFile(cacheObject, toRemove));
    }

    await Future.wait(futures);
    await provider.deleteAll(toRemove);
  }

  @override
  Future<void> emptyCache() async {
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

  Future<void> _removeCachedFile(
    CacheObject cacheObject,
    List<int> toRemove,
  ) async {
    if (toRemove.contains(cacheObject.id)) return;

    toRemove.add(cacheObject.id!);
    if (_memCache.containsKey(cacheObject.key)) {
      _memCache.remove(cacheObject.key);
    }
    if (_futureCache.containsKey(cacheObject.key)) {
      await _futureCache.remove(cacheObject.key);
    }

    final file = await fileSystem.createFile(cacheObject.relativePath);

    if (file.existsSync()) {
      final rescue = _rescueEvictedFile;
      if (rescue != null) {
        try {
          await rescue(cacheObject, file);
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
    // repository after this method returns (#219).
    _scheduledCleanup?.cancel();
    _scheduledCleanup = null;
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
