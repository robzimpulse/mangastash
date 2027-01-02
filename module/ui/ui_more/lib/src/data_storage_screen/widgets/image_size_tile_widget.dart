import 'dart:developer';

import 'package:core_storage/core_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:ui_common/ui_common.dart';

/// An action of an [ImageSizeTileWidget]. [tooltip] starts with a verb, because
/// it is also the end of the message "Failed to …".
class ImageSizeAction {
  const ImageSizeAction({
    required this.tooltip,
    required this.icon,
    required this.onRun,
    this.onConfirm,
  });

  final String tooltip;

  final IconData icon;

  final AsyncCallback onRun;

  /// Asks the user first; only the answer `true` runs the action.
  final AsyncValueGetter<bool?>? onConfirm;
}

/// A row with the size of stored images and the actions that change it. One
/// action runs at a time; after it, the row reads the size again (#372).
///
/// Usage: `ImageSizeTileWidget(title: ..., onReadSize: cacheManager.getSize,
/// actions: [ImageSizeAction(...)])`.
class ImageSizeTileWidget extends StatefulWidget {
  const ImageSizeTileWidget({
    super.key,
    required this.title,
    required this.onReadSize,
    required this.actions,
  });

  final String title;

  final AsyncValueGetter<int> onReadSize;

  final List<ImageSizeAction> actions;

  @override
  State<ImageSizeTileWidget> createState() => _ImageSizeTileWidgetState();
}

class _ImageSizeTileWidgetState extends State<ImageSizeTileWidget> {
  late Future<int> _size = _readSize();

  /// The tooltip of the action that runs.
  String? _running;

  // An error can come before the next frame listens to it. The row shows it.
  Future<int> _readSize() => widget.onReadSize()..ignore();

  Future<void> _onTap(ImageSizeAction action) async {
    if (action.onConfirm case final onConfirm?) {
      if (await onConfirm() != true) return;
    }
    // A second tap can come before the question is open.
    if (!mounted || _running != null) return;
    setState(() => _running = action.tooltip);
    try {
      await action.onRun();
    } catch (error) {
      final message = 'Failed to ${action.tooltip.toLowerCase()}';
      log(message, error: error);
      if (mounted) context.showSnackBar(message: message);
    }
    if (!mounted) return;
    setState(() {
      _running = null;
      _size = _readSize();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(widget.title),
      subtitle: FutureBuilder(
        future: _size,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Size unknown');
          final size = snapshot.data;
          if (size == null) return const Text('Calculating size…');
          return Text('Size: ${size.formattedSize}');
        },
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final action in widget.actions)
            IconButton(
              tooltip: action.tooltip,
              onPressed: _running == null ? () => _onTap(action) : null,
              icon:
                  _running == action.tooltip
                      ? const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(),
                      )
                      : Icon(action.icon),
            ),
        ],
      ),
    );
  }
}
