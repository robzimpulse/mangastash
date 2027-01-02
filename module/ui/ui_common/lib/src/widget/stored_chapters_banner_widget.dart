// StoredChaptersBannerWidget (issue #385): the banner above the chapter list
// while the source could not be reached and the list shows the stored chapters.
//
// Usage:
//   StoredChaptersBannerWidget(sourceName: 'Manga Dex', onRetry: reload);
// Inside a NestedScrollView, pass it as `ListWidget.header`.
import 'package:flutter/material.dart';

/// Says that the chapters are the saved ones, and offers to ask the source
/// again; see the file comment above.
class StoredChaptersBannerWidget extends StatelessWidget {
  const StoredChaptersBannerWidget({
    super.key,
    required this.sourceName,
    required this.onRetry,
  });

  /// Display name of the source that could not be reached.
  final String sourceName;

  /// Asks the source for the chapters again.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSecondaryContainer;

    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_off, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Could not reach $sourceName. These are your saved '
                    'chapters; new ones can be missing.',
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
              ],
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: color),
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
