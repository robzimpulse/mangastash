/// Raised when a chapter reader page contains its reader container but has no
/// image URLs yet (e.g. a freshly published chapter before images upload).
///
/// Distinct from `FailedParsingHtmlException` and `SourceScriptException`: the
/// source script is working, so the UI offers Retry (and Open Debug Browser)
/// instead of Fix source, while `validateOrEvict` still drops the runner cache
/// and keeps the `#114` guard against syncing an empty chapter as filled.
class EmptyChapterException implements Exception {
  const EmptyChapterException(this.url, {this.source});

  final String url;

  final String? source;

  @override
  String toString() {
    if (source != null) {
      return 'EmptyChapterException : Chapter at $url has no images yet (source $source)';
    }
    return 'EmptyChapterException : Chapter at $url has no images yet';
  }
}
