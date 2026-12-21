// CreatePromptBuilder: builds the self-contained "create a new MangaStash
// source" prompt from the shipped markdown template and one live bundled
// reference script (manga-katana.js).
//
// Usage:
//   final prompt = await CreatePromptBuilder(loadAsset: rootBundle.loadString)
//       .build(targetUrl: 'https://example.com');
import 'dart:async';

/// Builds a chatbot prompt for authoring a new MangaStash JS source script.
///
/// The template holds three placeholders, replaced in a single pass (so
/// placeholder-like text inside a target URL is never expanded):
/// `{{target_url}}` (the user's target site URL, or [defaultTargetUrl] when
/// blank), `{{example_script}}` (the live bundled reference script) and
/// `{{user_agent}}` (the User-Agent the app sends, read at build time).
class CreatePromptBuilder {
  /// Packaged asset path of the create-source prompt template.
  static const String templateAsset =
      'packages/domain_manga/assets/prompt/create_source_prompt.md';

  /// Packaged asset path of the shipped script embedded as a live example.
  static const String exampleScriptAsset =
      'packages/domain_manga/assets/sources/manga-katana.js';

  /// Fallback target text when the user leaves the target URL blank.
  static const String defaultTargetUrl =
      '(not specified — ask me for the manga website URL before writing '
      'the script)';

  final Future<String> Function(String path) loadAsset;

  /// Reads the User-Agent the app sends; called on every [build] so a
  /// published UA is used even when the builder was created before it.
  final String Function() userAgent;

  const CreatePromptBuilder({
    required this.loadAsset,
    required this.userAgent,
  });

  /// Builds the prompt for [targetUrl] (optional).
  Future<String> build({String? targetUrl}) async {
    final template = await loadAsset(templateAsset);
    final example = await loadAsset(exampleScriptAsset);
    final trimmedUrl = targetUrl?.trim() ?? '';
    final values = <String, String>{
      'target_url': trimmedUrl.isEmpty ? defaultTargetUrl : trimmedUrl,
      'example_script': example.trim(),
      'user_agent': userAgent(),
    };
    return template.replaceAllMapped(
      RegExp(r'\{\{(target_url|example_script|user_agent)\}\}'),
      (match) => values[match.group(1)]!,
    );
  }
}
