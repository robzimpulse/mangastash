import 'package:core_route/core_route.dart';
import 'package:flutter/material.dart';
import 'package:service_locator/service_locator.dart';

class TextFieldDialog extends PopupDialogRoute {
  TextFieldDialog({
    super.key,
    super.name,
    required ServiceLocator locator,
    required String title,
    ValueChanged<String>? onSubmitted,
  }) : super(
         child:
             (context) => _TextFieldDialogBody(
               title: title,
               onSubmitted: onSubmitted,
             ),
       );
}

/// The dialog body as a StatefulWidget so it owns its text controller for
/// the route's lifetime (issue #221): the old inline builder created a bare
/// `TextEditingController` that was never disposed on barrier/back dismiss,
/// was recreated on every rebuild (keyboard insets rebuild dialogs, wiping
/// typed text), and was `dispose()`d *before* `onSubmitted` while the
/// TextField was still mounted — a second submit then used a disposed
/// controller.
class _TextFieldDialogBody extends StatefulWidget {
  const _TextFieldDialogBody({required this.title, this.onSubmitted});

  final String title;
  final ValueChanged<String>? onSubmitted;

  @override
  State<_TextFieldDialogBody> createState() => _TextFieldDialogBodyState();
}

class _TextFieldDialogBodyState extends State<_TextFieldDialogBody> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    // Read the text before the callback runs: callers own the navigation
    // (this page is popped via context.pop inside onSubmitted), and the
    // controller disposes with this State, after the dialog is gone.
    final text = _controller.text;
    widget.onSubmitted?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: _submit, child: const Text('Submit')),
      ],
    );
  }
}
