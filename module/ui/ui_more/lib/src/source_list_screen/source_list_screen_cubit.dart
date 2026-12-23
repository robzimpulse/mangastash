// SourceListScreenCubit: drives the source list screen (issue #115, spec §8).
// It mirrors SourceRegistry.entries and the enabled sources, toggles sources on
// and off through UpdateSourcesUseCase, and resets/deletes sources through the
// registry.
//
// Errors become the one-shot [SourceListScreenState.message]; the UI shows it
// and calls [clearMessage].
//
// Usage: `SourceListScreenCubit(registry: ..., listenSourcesUseCase: ...,
// updateSourcesUseCase: ...)`; see SourceListScreen for the UI side.
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga_external/entity_manga_external.dart';
import 'package:rxdart/rxdart.dart';
import 'package:safe_bloc/safe_bloc.dart';

import 'source_list_screen_state.dart';

class SourceListScreenCubit extends Cubit<SourceListScreenState>
    with AutoSubscriptionMixin {
  final SourceRegistry _registry;
  final ListenSourcesUseCase _listenSourcesUseCase;
  final UpdateSourcesUseCase _updateSourcesUseCase;

  /// Saves still running. Until it is 0 the stored sources are older than
  /// the switches on screen.
  int _pendingSaves = 0;

  SourceListScreenCubit({
    required SourceRegistry registry,
    required ListenSourcesUseCase listenSourcesUseCase,
    required this._updateSourcesUseCase,
    SourceListScreenState initialState = const SourceListScreenState(),
  }) : _registry = registry,
       _listenSourcesUseCase = listenSourcesUseCase,
       super(
         initialState.copyWith(
           entries: registry.entries.valueOrNull,
           builtInNames: _builtInNames(registry),
           enabledNames: _names(listenSourcesUseCase.sourceStateStream),
         ),
       ) {
    addSubscription(
      registry.entries.distinct().listen(
        (entries) => emit(
          state.copyWith(
            entries: entries,
            builtInNames: _builtInNames(registry),
          ),
        ),
      ),
    );
    addSubscription(
      listenSourcesUseCase.sourceStateStream.distinct().listen((sources) {
        if (_pendingSaves > 0) return;
        emit(state.copyWith(enabledNames: {...sources.map((e) => e.name)}));
      }),
    );
  }

  static List<String> _builtInNames(SourceRegistry registry) {
    return [
      for (final source in registry.values)
        if (source.builtIn) source.name,
    ];
  }

  static Set<String> _names(ValueStream<List<SourceExternal>> stream) {
    return {...?stream.valueOrNull?.map((e) => e.name)};
  }

  /// Enables or disables the source called [name].
  Future<void> toggle({required String name, required bool enabled}) async {
    final names = {...state.enabledNames}..remove(name);
    if (enabled) {
      if (_registry.fromName(name) == null) return;
      names.add(name);
    }
    await _updateEnabled(names);
  }

  /// Restores the built-in script of the shipped source [id].
  Future<void> reset({required String id}) async {
    try {
      await _registry.reset(id);
    } catch (error) {
      emit(state.copyWith(message: _describe(error)));
    }
  }

  /// Deletes the custom source [id] called [name] and drops it from the
  /// enabled sources.
  Future<void> delete({required String id, required String name}) async {
    try {
      await _registry.delete(id);
      await _updateEnabled({...state.enabledNames}..remove(name));
    } catch (error) {
      emit(state.copyWith(message: _describe(error)));
    }
  }

  /// Marks the current message as shown.
  void clearMessage() => emit(state.copyWith(clearMessage: true));

  /// Shows [names] at once and then saves them, so that the next change
  /// starts from them. When the last pending save ends, the switches show the
  /// stored sources again, so a failed save goes back.
  Future<void> _updateEnabled(Set<String> names) async {
    final sources = [for (final name in names) ?_registry.fromName(name)];
    emit(state.copyWith(enabledNames: {...sources.map((e) => e.name)}));
    _pendingSaves++;
    try {
      await _updateSourcesUseCase.updateSources(sources: sources);
    } catch (error) {
      emit(state.copyWith(message: _describe(error)));
    } finally {
      if (--_pendingSaves == 0) {
        emit(
          state.copyWith(
            enabledNames: _names(_listenSourcesUseCase.sourceStateStream),
          ),
        );
      }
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
