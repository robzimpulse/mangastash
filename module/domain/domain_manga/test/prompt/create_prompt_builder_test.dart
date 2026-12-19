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
      );

      final prompt = await builder.build(
        targetUrl: '  https://example.com/manga  ',
      );

      expect(prompt, contains('https://example.com/manga'));
      expect(prompt, contains('==MangaStashSource=='));
      expect(prompt, contains('const source ='));
      expect(prompt, contains(exampleScript.trim()));
      expect(prompt, contains('```js'));
      for (final placeholder in const ['{{target_url}}', '{{example_script}}']) {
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

    test('real template states the contract and rules', () {
      for (final needle in const [
        '==MangaStashSource==',
        'contract',
        'hosts',
        'timeouts',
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
      ]) {
        expect(template, contains(needle), reason: needle);
      }
    });
  });
}
