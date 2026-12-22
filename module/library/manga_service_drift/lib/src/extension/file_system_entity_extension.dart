import 'package:file/file.dart';

extension FileSystemEntityExtension on FileSystemEntity {
  /// The [filename] without its extension. The parts of the path are read with
  /// the path style of the entity's file system.
  String? get name => fileSystem.path.basenameWithoutExtension(path);

  /// The extension without its dot, or empty when there is none.
  String? get ext => fileSystem.path.extension(path).replaceFirst('.', '');

  /// The last component of the path.
  String? get filename => basename;
}

extension FileStatExtension on FileStat {
  double get sizeInKb => size.inKb;
  double get sizeInMb => size.inMb;
  double get sizeInGb => size.inGb;
  String get formattedSize => size.formattedSize;
}

extension DirectorySize on Directory {
  Future<int> get size async {
    var total = 0;

    for (final child in await list().toList()) {
      if (child is File) {
        total += await child.stat().then((value) => value.size);
      }

      if (child is Directory) {
        total += await child.size;
      }
    }

    return total;
  }
}

extension IntExtension on int {
  double get inKb => this / (1024);

  double get inMb => inKb / (1024);

  double get inGb => inMb / (1024);

  String get formattedSize {
    if (this < 1000) return '$this b';
    if (inKb < 1000) return '${inKb.toStringAsFixed(2)} Kb';
    if (inMb < 1000) return '${inMb.toStringAsFixed(2)} Mb';
    return '${inGb.toStringAsFixed(2)} Gb';
  }
}
