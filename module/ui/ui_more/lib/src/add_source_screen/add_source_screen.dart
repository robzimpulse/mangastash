// AddSourceScreen: form screen to add a custom (or replacement) JavaScript
// source. Offers an optional target website URL field, a "Generate prompt"
// button that copies a self-contained chatbot prompt, a "Paste script" button
// that extracts the script from the clipboard, and a monospace script editor.
// Submitting validates the script, shows inline errors on parse/save failures,
// opens the trust confirmation dialog, saves/enables the source, and invokes
// [onAdded].
//
// Usage: `AddSourceScreen.create(locator: locator, onAdded: () => ...)`.
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'add_source_screen_cubit.dart';
import 'add_source_screen_state.dart';

/// Screen for creating a prompt and adding a JavaScript source script.
class AddSourceScreen extends StatefulWidget {
  const AddSourceScreen({super.key, required this.onAdded});

  /// Key of the optional target website URL field.
  static const Key urlKey = ValueKey('add-source-url');

  /// Key of the monospace script input field.
  static const Key codeKey = ValueKey('add-source-code');

  // `hosts` is self-declared header text: the runtime gates top-level
  // navigation only, not fetch()/XHR from inside the page, so the list must
  // never read like an enforced boundary (review on #194).
  static const String trustCopy =
      "Scripts run inside the site's page and can contact any website — "
      "they run with this app's network identity and the site's cookies, so "
      'they can send data anywhere. Only add scripts you trust.';

  /// Called after a source is confirmed and saved.
  final VoidCallback onAdded;

  /// Creates an [AddSourceScreen] wired to its cubit via [locator].
  static Widget create({
    required ServiceLocator locator,
    required VoidCallback onAdded,
  }) {
    return BlocProvider(
      create: (context) {
        return AddSourceScreenCubit(
          registry: locator(),
          listenSourcesUseCase: locator(),
          updateSourcesUseCase: locator(),
          promptBuilder: locator(),
        );
      },
      child: AddSourceScreen(onAdded: onAdded),
    );
  }

  @override
  State<AddSourceScreen> createState() => _AddSourceScreenState();
}

class _AddSourceScreenState extends State<AddSourceScreen> {
  late final TextEditingController _url;
  late final TextEditingController _code;

  /// True while confirmation or saving is in progress.
  bool _saving = false;

  /// True while the cubit's code is being written into [_code], so the
  /// controller listener does not echo it back to the cubit.
  bool _syncing = false;

  AddSourceScreenCubit get _cubit => context.read();

  @override
  void initState() {
    super.initState();
    final state = _cubit.state;
    _url = TextEditingController(text: state.targetUrl);
    _code = TextEditingController(text: state.code);
    _code.addListener(_onCodeChanged);
  }

  void _onCodeChanged() {
    if (_syncing) return;
    _cubit.updateCode(_code.text);
  }

  /// Writes the cubit's current code into [_code] when an external action
  /// (Paste script) updates it; a no-op while the controller is ahead.
  void _applyCubitCode() {
    final code = _cubit.state.code;
    if (_code.text == code) return;
    _syncing = true;
    try {
      _code.value = TextEditingValue(
        text: code,
        selection: const TextSelection.collapsed(offset: 0),
      );
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<AddSourceScreenCubit, AddSourceScreenState>(
          listenWhen: (prev, curr) => prev.message != curr.message,
          listener: (context, state) {
            final message = state.message;
            if (message == null) return;
            context.showSnackBar(message: message);
            _cubit.clearMessage();
          },
        ),
        BlocListener<AddSourceScreenCubit, AddSourceScreenState>(
          listenWhen: (prev, curr) => prev.code != curr.code,
          listener: (context, state) => _applyCubitCode(),
        ),
      ],
      child: BlocBuilder<AddSourceScreenCubit, AddSourceScreenState>(
        builder: (context, state) {
          return ScaffoldScreen(
            appBar: AppBar(
              title: const Text('Add source'),
              actions: [
                IconButton(
                  tooltip: 'Add',
                  icon: const Icon(Icons.check),
                  onPressed: state.canSubmit && !_saving ? _onAdd : null,
                ),
              ],
            ),
            body: _buildBody(context, state),
          );
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, AddSourceScreenState state) {
    final theme = Theme.of(context);
    final error = state.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _Banner(text: error, color: theme.colorScheme.errorContainer),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: AddSourceScreen.urlKey,
                  controller: _url,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartQuotesType: SmartQuotesType.disabled,
                  smartDashesType: SmartDashesType.disabled,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Target website URL (optional)',
                    hintText: 'https://example.com',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: _cubit.updateTargetUrl,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: _cubit.generatePrompt,
                      child: const Text('Generate prompt'),
                    ),
                    OutlinedButton(
                      onPressed: _cubit.pasteScript,
                      child: const Text('Paste script'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: AddSourceScreen.codeKey,
                  controller: _code,
                  maxLines: null,
                  minLines: 12,
                  keyboardType: TextInputType.multiline,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartQuotesType: SmartQuotesType.disabled,
                  smartDashesType: SmartDashesType.disabled,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Source script',
                    alignLabelWithHint: true,
                    hintText: '// ==MangaStashSource==\n// { ... }',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<bool> _confirm({
    required String title,
    required List<Widget> content,
    required String confirmText,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: content,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirmText),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _onAdd() async {
    if (_saving) return;
    final pending = _cubit.prepareAdd();
    if (pending == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final replaces = pending.replaces;
      final script = pending.script;
      final confirmed = await _confirm(
        title: replaces == null ? 'Add source' : 'Replace ${script.name}?',
        content: [
          Text(script.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          // Declared, not enforced: the header's `hosts` is self-declared text
          // and the page's own fetch() calls are not policed (see trustCopy).
          const Text('Declared hosts (not enforced):'),
          for (final host in script.hosts) Text(host),
          const SizedBox(height: 12),
          const Text(AddSourceScreen.trustCopy),
        ],
        confirmText: replaces == null ? 'Add and enable' : 'Replace',
      );
      if (!confirmed || !mounted) return;
      final saved = await _cubit.confirmAdd(pending);
      if (saved && mounted) widget.onAdded();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// A full-width coloured message box for inline parse or save errors.
class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
    );
  }
}
