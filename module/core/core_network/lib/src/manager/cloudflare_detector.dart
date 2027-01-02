import '../exception/cloudflare_challenge_exception.dart';

/// Cloudflare challenge/block pages seen instead of the requested content.
/// Detection matches on title and content markers — Cloudflare ships several
/// variants ("Just a moment...", "Attention Required!", managed/JS
/// challenges) and a single exact title match misses them all.
///
/// Deliberately excluded: generic titles a legitimate page can carry
/// ("access denied", "please wait" — redirect interstitials on aggregator
/// sites use both). Those pages are only classified as challenges through
/// [_challengeHtmlMarkers], which real challenge pages always hit.
const List<String> _challengeTitles = [
  'just a moment',
  'attention required',
  'checking your browser',
  'ddos protection by',
];

/// Stands for the page HTML when [cloudflareCheckProbe] found a check page.
const String cloudflareCheckMarker = '/cdn-cgi/challenge-platform/';

/// Markers that only occur on challenge pages, not on ordinary content that
/// merely mentions Cloudflare.
const List<String> _challengeHtmlMarkers = [
  cloudflareCheckMarker,
  'checking your browser before accessing',
  'cf-browser-verification',
  'cf_chl_opt',
  'ray id</', // challenge footer row; a plain link to cloudflare.com won't hit
];

/// JavaScript that is true on a check page of Cloudflare, in any language: the
/// page translates its title less than a second after it opens (#360).
///
/// It looks for the script that runs the check. Nothing else is reliable:
/// normal pages load another script from `/cdn-cgi/challenge-platform/`, which
/// also sets `_cf_chl_opt`, and the check page renames the fields of
/// `_cf_chl_opt` when it starts.
const String cloudflareCheckProbe =
    "document.querySelector('script[src*=\"/cdn-cgi/challenge-platform/\"]"
    "[src*=\"/orchestrate/\"]') !== null";

/// Whether the loaded page [title]/[html] is a Cloudflare challenge or block
/// page rather than real content.
bool isCloudflareChallenge({String? title, String? html}) {
  final normalizedTitle = title?.trim().toLowerCase();

  if (normalizedTitle != null) {
    for (final candidate in _challengeTitles) {
      if (normalizedTitle.contains(candidate)) return true;
    }
  }

  if (html != null && html.isNotEmpty) {
    final normalizedHtml = html.toLowerCase();
    for (final marker in _challengeHtmlMarkers) {
      if (normalizedHtml.contains(marker)) return true;
    }
  }

  return false;
}

/// Runs [attempt] until it yields a non-challenge page or [attemptCount] is
/// exhausted, waiting [delay] between attempts — a challenge page sometimes
/// clears on a plain reload. Non-challenge failures propagate untouched.
/// [onExhausted] fires with the terminal [CloudflareChallengeException]
/// right before it is thrown, so callers can observe the terminal state
/// (e.g. mark the webview observer's entry as errored).
Future<(String, String?)> fetchWithCloudflareRetry({
  required String url,
  required int attemptCount,
  required Future<void> Function(Duration) delay,
  required Future<(String, String?)> Function() attempt,
  void Function(Object error)? onExhausted,
}) async {
  for (var i = 0; i < attemptCount; i++) {
    if (i > 0) await delay(Duration(seconds: 2));
    final (html, title) = await attempt();

    if (!isCloudflareChallenge(title: title, html: html)) {
      return (html, title);
    }
  }

  final error = CloudflareChallengeException(url);
  onExhausted?.call(error);
  throw error;
}
