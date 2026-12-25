// Tests for tool/ci_tests.dart: which modules it finds, the combined test file
// it writes for each module, and the merged coverage report (#272).
// Run: fvm flutter test test/tool/ci_tests_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ci_tests.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('ci_tests'));
  tearDown(() => root.deleteSync(recursive: true));

  void add(String path) {
    File('${root.path}/$path').createSync(recursive: true);
  }

  test('finds each package with tests, without a list to edit', () {
    add('pubspec.yaml');
    add('test/app_test.dart');
    add('module/core/a/pubspec.yaml');
    add('module/core/a/test/src/a_test.dart');
    // No tests, no pubspec, a copy of the repo and build output: all left out.
    add('module/core/b/pubspec.yaml');
    add('module/core/b/test/mock.dart');
    add('module/core/c/test/c_test.dart');
    add('.worktrees/x/pubspec.yaml');
    add('.worktrees/x/test/x_test.dart');
    add('module/core/a/build/d/pubspec.yaml');
    add('module/core/a/build/d/test/d_test.dart');

    expect(findModules(root), ['.', 'module/core/a']);
  });

  test('the test files of a package do not include those of its modules', () {
    add('test/b_test.dart');
    add('test/screen/a_test.dart');
    add('test/helper.dart');
    add('module/core/a/test/src/a_test.dart');

    expect(testFiles(root), ['b_test.dart', 'screen/a_test.dart']);
  });

  test('the combined file runs each test file in a group with its name', () {
    final source = combinedTest(['b_test.dart', 'screen/a_test.dart']);

    expect(source, contains("import 'b_test.dart' as t0;"));
    expect(source, contains("import 'screen/a_test.dart' as t1;"));
    expect(source, contains("group('b_test.dart', t0.main);"));
    expect(source, contains("group('screen/a_test.dart', t1.main);"));
  });

  test('the merged report has repo paths and no generated code', () {
    final merged = mergeCoverage({
      '.': 'SF:lib/main.dart\nDA:1,1\nLF:1\nLH:1\nend_of_record\n',
      'module/core/a':
          'SF:lib/a.dart\nDA:1,0\nLF:1\nLH:0\nend_of_record\n'
          'SF:lib/a.g.dart\nDA:1,0\nLF:9\nLH:0\nend_of_record\n',
    });

    expect(
      merged,
      'SF:lib/main.dart\nDA:1,1\nLF:1\nLH:1\nend_of_record\n'
      'SF:module/core/a/lib/a.dart\nDA:1,0\nLF:1\nLH:0\nend_of_record\n',
    );
  });
}
