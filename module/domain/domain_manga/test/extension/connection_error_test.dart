// Tests for isConnectionError: which errors mean that the request did not
// reach the site (#358).
//
// Run with: fvm flutter test test/extension/connection_error_test.dart
import 'package:core_network/core_network.dart';
import 'package:domain_manga/src/extension/connection_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cause = DioException(requestOptions: RequestOptions());

  for (final (name, error, expected) in <(String, Object, bool)>[
    ('a lost connection', NetworkException(cause: cause), true),
    (
      'a page that did not load',
      PageLoadException('https://example.com', 'offline'),
      true,
    ),
    (
      'a script that did not start',
      const SourceScriptException(
        function: 'manga',
        message: 'offline',
        loadFailed: true,
      ),
      true,
    ),
    (
      'a script fault',
      const SourceScriptException(function: 'manga', message: 'boom'),
      false,
    ),
    (
      'an HTTP status',
      HttpStatusException(statusCode: 500, cause: cause),
      false,
    ),
    ('a bot check', BotChallengeException('https://example.com'), false),
    ('a missing title', DataNotFoundException(), false),
  ]) {
    test('$name: $expected', () {
      expect(isConnectionError(error), expected);
    });
  }
}
