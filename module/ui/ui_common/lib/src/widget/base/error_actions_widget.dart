// ErrorActionsWidget: an error text and the actions that answer it, in this
// order: "Open Debug Browser" for a recrawlable error, "Retry" when `onRetry`
// is set, and "Fix source" for a script failure that names its source (issue
// #115). GridWidget and ListWidget show it in place of the list, or under the
// items when a next page failed (issue #322).
//
// Usage: `ErrorActionsWidget(error: error, onRetry: ...,
// onTapRecrawl: ..., onTapFixSource: ...)`.
import 'package:core_network/core_network.dart';
import 'package:flutter/material.dart';

import '../../util/fix_source_target.dart';

/// The centred error text and action buttons; see the file comment above.
class ErrorActionsWidget extends StatelessWidget {
  const ErrorActionsWidget({
    super.key,
    required this.error,
    this.onRetry,
    this.onTapRecrawl,
    this.onTapFixSource,
  });

  final Exception error;

  /// The "Retry" action; the button is hidden when null.
  final VoidCallback? onRetry;

  final ValueSetter<String>? onTapRecrawl;

  final ValueSetter<FixSourceTarget>? onTapFixSource;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(error.toString(), textAlign: TextAlign.center),
        if (isRecrawlableError(error)) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => onTapRecrawl?.call(recrawlUrlOf(error)!),
            child: const Text('Open Debug Browser'),
          ),
        ],
        if (onRetry != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
        if (fixSourceTargetOf(error) case final target?)
          if (onTapFixSource != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => onTapFixSource?.call(target),
              child: const Text('Fix source'),
            ),
          ],
      ],
    );
  }
}
