// FakeIOOverride: routes dart:io File/Directory construction to the given
// fakes inside `IOOverrides.runWithIOOverrides` (used by the testScreen
// harness in test/extension/patrol_tester_extension.dart).
//
// Since Dart 3.13 `IOOverrides` is a `base` class, so it can only be
// extended (no longer implemented by a Mock); members not overridden here
// fall back to the default IOOverrides behaviour.
//
// Reads of flutter_test's bundled assets (UNIT_TEST_ASSETS) stay on the real
// file system: the test binding serves asset bytes from disk through dart:io,
// and faking those reads breaks every bundled asset image.
//
// Usage: `FakeIOOverride(directory: FakeDirectory(), file: FakeFile())`.
import 'package:universal_io/universal_io.dart';

import 'fake_directory.dart';
import 'fake_file.dart';

base class FakeIOOverride extends IOOverrides {
  FakeIOOverride({required this._directory, required this._file});

  final FakeDirectory _directory;
  final FakeFile _file;

  /// flutter_test's bundled-asset folder (served from real disk), or null
  /// outside `flutter test`.
  static final String? _assetFolder =
      Platform.environment['UNIT_TEST_ASSETS'];

  @override
  File createFile(String path) {
    final assets = _assetFolder;
    if (assets != null && path.startsWith(assets)) {
      return super.createFile(path);
    }
    return _file;
  }

  @override
  Directory createDirectory(String path) => _directory;

  @override
  Directory getCurrentDirectory() => _directory;
}
