// The "source disabled" failure (issue #286): returned by AddToLibraryUseCase
// and RemoveFromLibraryUseCase while the manga's source is turned off, so the
// screens can tell the user to turn it on.
//
// Usage:
//   return Error(SourceDisabledException(sourceName: source));

/// A library change refused because the source [sourceName] is turned off.
class SourceDisabledException implements Exception {
  const SourceDisabledException({required this.sourceName});

  /// Name of the disabled source.
  final String sourceName;

  @override
  String toString() => 'Source $sourceName is disabled';
}
