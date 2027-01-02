
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'get_root_path_use_case.dart';

/// Lets the user pick one file through the system file dialog.
///
/// The dialog itself grants access to the chosen file, so no storage
/// permission is needed.
class FilePickerUseCase {
  final GetRootPathUseCase _getRootPathUseCase;

  const FilePickerUseCase({required this._getRootPathUseCase});

  /// Returns the bytes of the picked file, or null when the user cancelled.
  ///
  /// [allowedExtensions] are written without a dot, for example `sqlite`.
  /// The iOS dialog cannot filter by them and shows all files, so there a
  /// picked file with another extension throws a [FormatException].
  Future<Uint8List?> execute({required List<String> allowedExtensions}) async {
    String initialDirectory = _getRootPathUseCase.rootPath.path;

    if (defaultTargetPlatform == TargetPlatform.android) {
      initialDirectory = '/storage/emulated/0';
    }

    // The iOS plugin turns extensions into system file types and drops the ones
    // iOS does not know, such as `sqlite`: every file would be greyed out.
    final showAllFiles =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select file',
      initialDirectory: initialDirectory,
      type: showAllFiles ? FileType.any : FileType.custom,
      allowedExtensions: showAllFiles ? null : allowedExtensions,
      withReadStream: true,
    );

    final file = result?.files.firstOrNull;
    final name = file?.name.toLowerCase();
    // Only here: Android can return valid files without an extension.
    if (showAllFiles &&
        name != null &&
        !allowedExtensions.any((e) => name.endsWith('.${e.toLowerCase()}'))) {
      throw FormatException(
        'Expected a file of type ${allowedExtensions.join(', ')}',
        file?.name,
      );
    }
    final stream = file?.readStream;
    if (stream == null) return null;
    // Not one list of all bytes first: that takes 20 times the size of the
    // file, and a backup can be large (#377).
    final bytes = BytesBuilder(copy: false);
    await stream.forEach(bytes.add);
    return bytes.takeBytes();
  }
}
