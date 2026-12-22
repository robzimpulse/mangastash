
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
  Future<Uint8List?> execute({required List<String> allowedExtensions}) async {
    String initialDirectory = _getRootPathUseCase.rootPath.path;

    if (defaultTargetPlatform == TargetPlatform.android) {
      initialDirectory = '/storage/emulated/0';
    }

    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select file',
      initialDirectory: initialDirectory,
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      withReadStream: true,
    );

    final file = result?.files.firstOrNull;
    final bytes = await file?.readStream?.toList();
    if (bytes == null) return null;
    return Uint8List.fromList([...bytes.expand((e) => e)]);
  }
}
