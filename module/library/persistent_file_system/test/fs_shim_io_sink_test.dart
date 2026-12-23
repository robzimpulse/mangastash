/// Tests for [FsShimIOSink]'s error mapping: a failed write must reach the
/// caller as the dart:io exception type, never as the fs_shim one.
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:fs_shim/fs_memory.dart' show newFileSystemMemory;
import 'package:fs_shim/fs_shim.dart' as fs;
import 'package:persistent_file_system/src/fs_shim_io_sink.dart';

/// Write sink whose asynchronous members all fail with [error].
class _FailingSink implements StreamSink<List<int>> {
  _FailingSink(this.error);

  final Object error;

  Future<void> flush() => Future.error(error);

  @override
  Future<void> addStream(Stream<List<int>> stream) => Future.error(error);

  @override
  Future<void> close() => Future.error(error);

  @override
  Future<void> get done => Future.error(error);

  @override
  void add(List<int> data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
}

void main() {
  late FsShimIOSink sink;

  setUp(() async {
    // Only fs_shim itself can create its exception, so take a real one.
    final error = await newFileSystemMemory()
        .file('/missing.bin')
        .readAsBytes()
        .then<Object>((_) => fail('expected an error'), onError: (e) => e);
    expect(error, isA<fs.FileSystemException>());
    expect(error, isNot(isA<io.FileSystemException>()));
    sink = FsShimIOSink(_FailingSink(error), utf8);
  });

  final members = <String, Future<void> Function()>{
    'addStream': () => sink.addStream(const Stream.empty()),
    'flush': () => sink.flush(),
    'close': () => sink.close(),
    'done': () => sink.done,
  };

  for (final MapEntry(:key, :value) in members.entries) {
    test('$key maps fs_shim errors to dart:io', () async {
      await expectLater(value(), throwsA(isA<io.FileSystemException>()));
    });
  }
}
