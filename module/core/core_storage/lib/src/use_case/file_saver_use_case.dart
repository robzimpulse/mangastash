import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'get_root_path_use_case.dart';

/// Lets the user save data to a file through the system save dialog.
///
/// The dialog itself grants access to the chosen file, so no storage
/// permission is needed.
class FileSaverUseCase {
  final GetRootPathUseCase _getRootPathUseCase;
  final bool _isWeb;

  /// [_isWeb] is injected by tests; it defaults to [kIsWeb].
  const FileSaverUseCase({
    required this._getRootPathUseCase,
    this._isWeb = kIsWeb,
  });

  /// Saves [data] under the suggested name [filename].
  ///
  /// Returns false when the user cancelled the dialog. The web always returns
  /// true: the browser handles the download and reports no result.
  Future<bool> execute({String? filename, required Uint8List data}) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save to file',
      fileName: filename,
      initialDirectory:
          (defaultTargetPlatform == TargetPlatform.android)
              ? '/storage/emulated/0'
              : _getRootPathUseCase.rootPath.path,
      type: FileType.custom,
      allowedExtensions: ['sqlite'],
      bytes: data,
    );
    return _isWeb || path != null;
  }
}
