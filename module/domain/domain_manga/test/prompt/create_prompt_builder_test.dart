// Unit tests for CreatePromptBuilder and the shipped create_source_prompt.md
// template.
import 'dart:io';

import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CreatePromptBuilder', () {
    late String template;
    late String exampleScript;

    setUp(() {
      template = File(
        'assets/prompt/create_source_prompt.md',
      ).readAsStringSync();
      exampleScript = File('assets/sources/manga-katana.js').readAsStringSync();
    });

    test('loads template and example script from packaged asset paths', () async {
      final requested = <String>[];
      final builder = CreatePromptBuilder(
        loadAsset: (path) async {
          requested.add(path);
          if (path == CreatePromptBuilder.templateAsset) return template;
          if (path == CreatePromptBuilder.exampleScriptAsset) {
            return exampleScript;
          }
          throw StateError('Unexpected asset path: $path');
        },
        userAgent: () => 'UA',
      );

      await builder.build(targetUrl: 'https://example.com');

      expect(requested, [
        'packages/domain_manga/assets/prompt/create_source_prompt.md',
        'packages/domain_manga/assets/sources/manga-katana.js',
      ]);
    });

    test('fills every section of the real template', () async {
      final builder = CreatePromptBuilder(
        loadAsset: (path) async {
          return path == CreatePromptBuilder.templateAsset
              ? template
              : exampleScript;
        },
        userAgent: () => 'UA',
      );

      final prompt = await builder.build(
        targetUrl: '  https://example.com/manga  ',
      );

      expect(prompt, contains('https://example.com/manga'));
      expect(prompt, contains('==MangaStashSource=='));
      expect(prompt, contains('const source ='));
      expect(prompt, contains(exampleScript.trim()));
      expect(prompt, contains('```js'));
      expect(prompt, contains('UA'));
      for (final placeholder in const [
        '{{target_url}}',
        '{{example_script}}',
        '{{user_agent}}',
      ]) {
        expect(prompt, isNot(contains(placeholder)));
      }
    });

    test('uses default target URL when targetUrl is null or blank', () async {
      final builder = CreatePromptBuilder(
        loadAsset: (path) async {
          return path == CreatePromptBuilder.templateAsset
              ? 'Site: {{target_url}}\n{{example_script}}'
              : 'EXAMPLE';
        },
        userAgent: () => 'UA',
      );

      expect(
        await builder.build(),
        'Site: ${CreatePromptBuilder.defaultTargetUrl}\nEXAMPLE',
      );
      expect(
        await builder.build(targetUrl: '   \n\t  '),
        'Site: ${CreatePromptBuilder.defaultTargetUrl}\nEXAMPLE',
      );
    });

    test(
      'substitutes in a single pass: values are never re-expanded',
      () async {
        final builder = CreatePromptBuilder(
          loadAsset: (path) async {
            return path == CreatePromptBuilder.templateAsset
                ? '[{{target_url}}][{{example_script}}][{{other}}]'
                : 'code {{target_url}}';
          },
          userAgent: () => 'UA',
        );

        final prompt = await builder.build(
          targetUrl: 'https://x.com/{{example_script}}',
        );

        expect(
          prompt,
          '[https://x.com/{{example_script}}][code {{target_url}}][{{other}}]',
        );
      },
    );

    test('reads userAgent on every build', () async {
      var ua = 'Static/1';
      final builder = CreatePromptBuilder(
        loadAsset: (path) async => path == CreatePromptBuilder.templateAsset
            ? 'UA={{user_agent}}'
            : '',
        userAgent: () => ua,
      );

      expect(await builder.build(), 'UA=Static/1');
      ua = 'Published/2';
      expect(await builder.build(), 'UA=Published/2');
    });

    test('user agent joins the single pass', () async {
      final builder = CreatePromptBuilder(
        loadAsset: (path) async => path == CreatePromptBuilder.templateAsset
            ? '[{{target_url}}][{{user_agent}}][{{example_script}}]'
            : 'code',
        userAgent: () => 'UA {{target_url}}',
      );

      expect(
        await builder.build(targetUrl: 'https://x.com/{{user_agent}}'),
        '[https://x.com/{{user_agent}}][UA {{target_url}}][code]',
      );
    });

    test('real template asks the user to pass a human check (#310)', () {
      for (final needle in const [
        '## When a page has a human check',
        'does not mean that the app is blocked',
        'must never solve or bypass',
        'do not hide',
        'stop and wait for the answer',
        'A login wall is not a check',
        'save the script',
        'Open Debug Browser',
        'Browser Tester',
        'outerHTML',
      ]) {
        expect(template, contains(needle), reason: needle);
      }
      for (final old in const [
        'cannot solve them',
        'a human check the user must solve',
      ]) {
        expect(template, isNot(contains(old)), reason: old);
      }
    });

    test('real template states the contract and rules', () {
      for (final needle in const [
        '==MangaStashSource==',
        'contract',
        'hosts',
        'timeouts',
        'filters',
        'bothDirections',
        'excludeGenres',
        'withTitle',
        'searchUrl',
        'chaptersUrl',
        'tagsUrl',
        'hasNextPage',
        'coverUrl',
        'readableAt',
        'scanlationGroup',
        'ctx.waitFor',
        'ctx.sleep',
        'ctx.absUrl',
        'ctx.searchTerm',
        'version',
        'iOS 13.4',
        '{{target_url}}',
        '{{example_script}}',
        '# Probe the live site',
        '{{user_agent}}',
        '--dump-dom',
        'curl -A',
        'Just a moment',
        'Attention Required',
        '429',
        'Retry-After',
        'Turnstile',
        'age gate',
        'never solve',
        '15 page loads',
        '2 seconds',
        '__NEXT_DATA__',
        'Probe report',
        'Issue draft',
        'TODO(mangastash#issue)',
        'https://github.com/robzimpulse/mangastash/issues/new',
        'never file it yourself',
      ]) {
        expect(template, contains(needle), reason: needle);
      }
    });
  });
}
