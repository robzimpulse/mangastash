/// Runs the tests of each module as one file, and merges the coverage (#272).
///
/// `flutter test` compiles and starts each test file separately, which took
/// most of the CI time. One file per module that calls all others needs that
/// only once. The files are found each time, so there is no list to edit.
///
/// Usage, from the repo root: `melos run coverage:ci`. It calls:
/// - `dart tool/ci_tests.dart combine`: writes `test/all_tests.dart` in each
///   module with tests
/// - `dart tool/ci_tests.dart clean`: deletes these files again
/// - `dart tool/ci_tests.dart merge`: joins the reports of all modules in
///   `coverage/merged.lcov.info`, without generated code. Fails when the
///   report of a module is missing
library;

import 'dart:io';

/// Combined test file of a module. The name does not end with `_test.dart`,
/// so a normal `flutter test` never runs it.
const _combinedPath = 'test/all_tests.dart';

/// Report that `flutter test --coverage` writes in each module.
const _reportPath = 'coverage/lcov.info';

void main(List<String> args) {
  final root = Directory.current;
  final modules = findModules(root);

  switch (args) {
    case ['combine']:
      for (final module in modules) {
        final dir = Directory('${root.path}/$module');
        File(
          '${dir.path}/$_combinedPath',
        ).writeAsStringSync(combinedTest(testFiles(dir)));
        // A report of an older run must not count when this run fails.
        final report = File('${dir.path}/$_reportPath');
        if (report.existsSync()) report.deleteSync();
      }
      stdout.writeln('Combined the tests of ${modules.length} modules.');
    case ['clean']:
      for (final module in modules) {
        final file = File('${root.path}/$module/$_combinedPath');
        if (file.existsSync()) file.deleteSync();
      }
    case ['merge']:
      final reports = <String, String>{};
      for (final module in modules) {
        final report = File('${root.path}/$module/$_reportPath');
        if (report.existsSync()) reports[module] = report.readAsStringSync();
      }
      File('${root.path}/coverage/merged.lcov.info')
        ..createSync(recursive: true)
        ..writeAsStringSync(mergeCoverage(reports));
      stdout.writeln('Merged ${reports.length} of ${modules.length} reports.');
      final missing = modules.where((e) => !reports.containsKey(e));
      if (missing.isNotEmpty) {
        stderr.writeln('No coverage report of: ${missing.join(', ')}');
        exitCode = 1;
      }
    default:
      stderr.writeln('Usage: dart tool/ci_tests.dart combine|clean|merge');
      exitCode = 64;
  }
}

/// Paths of all packages with tests, relative to [root] and sorted; `'.'` is
/// [root] itself. Hidden directories (`.worktrees`, `.fvm`) and `build` are
/// left out.
List<String> findModules(Directory root) {
  final found = <String>[];
  void visit(Directory dir, String path) {
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        testFiles(dir).isNotEmpty) {
      found.add(path);
    }
    for (final child in dir.listSync(followLinks: false)) {
      final name = child.uri.pathSegments.lastWhere((e) => e.isNotEmpty);
      if (child is! Directory || name.startsWith('.') || name == 'build') {
        continue;
      }
      visit(child, path == '.' ? name : '$path/$name');
    }
  }

  visit(root, '.');
  return found..sort();
}

/// Test files of the package in [package], relative to its `test` directory
/// and sorted.
List<String> testFiles(Directory package) {
  final test = Directory('${package.path}/test');
  if (!test.existsSync()) return [];
  return [
    for (final entity in test.listSync(recursive: true, followLinks: false))
      if (entity is File && entity.path.endsWith('_test.dart'))
        entity.path
            .substring(test.path.length + 1)
            .replaceAll(Platform.pathSeparator, '/'),
  ]..sort();
}

/// Source of a test file that runs all [files], each in a group with its
/// name, so a failure in the log names the file.
String combinedTest(List<String> files) {
  final source = StringBuffer()
    ..writeln('// Written by tool/ci_tests.dart. Do not commit.')
    ..writeln('// ignore_for_file: type=lint')
    ..writeln("import 'package:flutter_test/flutter_test.dart';")
    ..writeln();
  for (final (index, file) in files.indexed) {
    source.writeln("import '$file' as t$index;");
  }
  source.writeln('\nvoid main() {');
  for (final (index, file) in files.indexed) {
    source.writeln("  group('$file', t$index.main);");
  }
  return (source..writeln('}')).toString();
}

/// Joins the lcov [reports] (module path to report). The paths in the result
/// are relative to the repo root, and generated code (`*.g.dart`) is left out.
String mergeCoverage(Map<String, String> reports) {
  const end = 'end_of_record\n';
  final merged = StringBuffer();
  for (final MapEntry(key: module, value: report) in reports.entries) {
    for (final record in report.split(end)) {
      final path = RegExp(
        r'^SF:(.+)$',
        multiLine: true,
      ).firstMatch(record)?.group(1);
      if (path == null || path.endsWith('.g.dart')) continue;
      merged
        ..write(
          module == '.' ? record : record.replaceFirst('SF:', 'SF:$module/'),
        )
        ..write(end);
    }
  }
  return merged.toString();
}
