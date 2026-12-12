// AddSourceScreenCubit: drives the Add source form screen.
// Builds a create-source prompt via CreatePromptBuilder and copies it to the
// clipboard, pastes/extracts chatbot replies via extractScriptFromReply, and
// runs the two-step add flow so the UI can show a trust dialog in between:
//   1. [prepareAdd] extracts, parses, and classifies the current script text,
//   2. [confirmAdd] saves it (and enables a brand-new source).
//
// Usage: `AddSourceScreenCubit(registry: ..., listenSourcesUseCase: ...,
// updateSourcesUseCase: ..., promptBuilder: ...)`; see AddSourceScreen.
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:flutter/services.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'add_source_screen_state.dart';

/// A script parsed from the form and waiting for the user's trust
/// confirmation. [replaces] is the entry that saving would overwrite, if any.
class PendingSource {
  final String code;
  final SourceScript script;
  final SourceEntry? replaces;

  const PendingSource({
    required this.code,
    required this.script,
    this.replaces,
  });
}

/// Cubit managing prompt generation, clipboard pasting, validation, and saving
/// on [AddSourceScreen].
class AddSourceScreenCubit extends Cubit<AddSourceScreenState> {
  final SourceRegistry _registry;
  final ListenSourcesUseCase _listenSourcesUseCase;
  final UpdateSourcesUseCase _updateSourcesUseCase;
  final CreatePromptBuilder _promptBuilder;

  AddSourceScreenCubit({
    required this._registry,
    required this._listenSourcesUseCase,
    required this._updateSourcesUseCase,
    required this._promptBuilder,
    AddSourceScreenState initialState = const AddSourceScreenState(),
  }) : super(initialState);

  List<SourceExternal> get _enabled {
    return _listenSourcesUseCase.sourceStateStream.valueOrNull ?? const [];
  }

  /// Records the optional target website URL.
  void updateTargetUrl(String url) {
    if (url == state.targetUrl) return;
    emit(state.copyWith(targetUrl: url));
  }

  /// Records the script text and clears any prior inline error.
  void updateCode(String code) {
    if (code == state.code) return;
    emit(state.copyWith(code: code, clearError: true));
  }

  /// Marks the current snackbar message as shown.
  void clearMessage() => emit(state.copyWith(clearMessage: true));

  /// Builds the create-source prompt for [state.targetUrl] and copies it to
  /// the clipboard.
  Future<void> generatePrompt() async {
    try {
      final prompt = await _promptBuilder.build(targetUrl: state.targetUrl);
      await Clipboard.setData(ClipboardData(text: prompt));
      emit(
        state.copyWith(message: 'Prompt copied — paste it into any chatbot'),
      );
    } catch (error) {
      emit(state.copyWith(message: error.toString()));
    }
  }

  /// Reads the clipboard, extracts a script block when present (falling back
  /// to raw text), and writes it into [state.code].
  Future<void> pasteScript() async {
    try {
      final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (raw == null || raw.trim().isEmpty) {
        emit(state.copyWith(message: 'Clipboard is empty'));
        return;
      }
      final extracted = extractScriptFromReply(raw);
      final code = (extracted == null || extracted.isEmpty) ? raw : extracted;
      emit(state.copyWith(code: code, clearError: true));
    } catch (error) {
      emit(state.copyWith(message: error.toString()));
    }
  }

  /// Extracts, parses, and classifies [state.code]. Returns `null` after
  /// setting an inline error when the script is invalid.
  PendingSource? prepareAdd() {
    try {
      final raw = state.code;
      final extracted = extractScriptFromReply(raw);
      final code = (extracted == null || extracted.isEmpty) ? raw : extracted;
      final script = SourceScript.parse(code);
      final target = _registry.classify(code);
      emit(state.copyWith(clearError: true));
      return PendingSource(
        code: code,
        script: script,
        replaces: switch (target) {
          ReplacesSource(:final entry) => entry,
          NewSource() => null,
        },
      );
    } catch (error) {
      emit(state.copyWith(error: _describe(error)));
      return null;
    }
  }

  /// Saves [pending]; a brand-new source is also enabled. Returns whether the
  /// save succeeded.
  Future<bool> confirmAdd(PendingSource pending) async {
    try {
      await _registry.save(pending.code);
      if (pending.replaces == null) {
        final name = pending.script.name;
        final source = _registry.fromName(name);
        if (source != null) {
          await _updateSourcesUseCase.updateSources(
            sources: [..._enabled.where((e) => e.name != name), source],
          );
        }
      }
      emit(state.copyWith(clearError: true));
      return true;
    } catch (error) {
      emit(state.copyWith(error: _describe(error)));
      return false;
    }
  }

  static String _describe(Object error) {
    return switch (error) {
      SourceScriptFormatException(:final message) => message,
      SourceScriptRejected(:final message) => message,
      _ => error.toString(),
    };
  }
}
