// The failed library change the browse, detail, library and search screens
// report (issue #286).
//
// Usage: a cubit puts it in `state.libraryFailure`; the screen shows
// `failure.message` in a snackbar.
import 'package:domain_manga/domain_manga.dart';
import 'package:equatable/equatable.dart';

/// An add to, or remove from, the library that returned [error].
class LibraryFailure extends Equatable {
  const LibraryFailure({required this.isRemoving, required this.error});

  /// True for a remove, false for an add.
  final bool isRemoving;

  /// The error the use case returned.
  final Exception error;

  /// The text to show. A disabled source asks to be turned on, unless the
  /// source no longer exists.
  String get message {
    final error = this.error;
    if (error is SourceDisabledException &&
        Sources.fromName(error.sourceName) != null) {
      return 'Turn on ${error.sourceName} to change this title';
    }
    return isRemoving
        ? 'Could not remove from library'
        : 'Could not add to library';
  }

  @override
  List<Object?> get props => [isRemoving, error];
}
