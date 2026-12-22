/// Error raised when a headless webview cannot load a page.
///
/// Purpose: carries the page [PageLoadException.url] and the platform's
/// reason ([PageLoadException.description], e.g.
/// `net::ERR_INTERNET_DISCONNECTED`), so a broken load fails at once and
/// never looks like an empty page.
/// Usage: thrown by `HeadlessWebviewManager` page and image fetches; script
/// runs map it to a `SourceScriptException` with `loadFailed: true`.
library;

/// Thrown when the main frame of a headless webview load fails.
class PageLoadException implements Exception {
  final String url;
  final String description;

  PageLoadException(this.url, this.description);

  @override
  String toString() => '$runtimeType : could not load $url: $description';
}
