// AddSourceScreenState: immutable state of the Add source form screen.
// Holds the optional target URL, the current script text, an inline error
// banner (parse or save rejection), and a one-shot snackbar message.
import 'package:equatable/equatable.dart';

/// Immutable state for [AddSourceScreen].
class AddSourceScreenState extends Equatable {
  /// Optional target website URL embedded into the generated prompt.
  final String targetUrl;

  /// Current script text in the form editor.
  final String code;

  /// Inline parse or save rejection message; null when none.
  final String? error;

  /// One-shot snackbar feedback (e.g. prompt copied, empty clipboard).
  final String? message;

  const AddSourceScreenState({
    this.targetUrl = '',
    this.code = '',
    this.error,
    this.message,
  });

  /// Whether the script field has non-whitespace text ready to submit.
  bool get canSubmit => code.trim().isNotEmpty;

  /// Returns a copy with the supplied fields replaced.
  AddSourceScreenState copyWith({
    String? targetUrl,
    String? code,
    String? error,
    bool clearError = false,
    String? message,
    bool clearMessage = false,
  }) {
    return AddSourceScreenState(
      targetUrl: targetUrl ?? this.targetUrl,
      code: code ?? this.code,
      error: clearError ? null : (error ?? this.error),
      message: clearMessage ? null : (message ?? this.message),
    );
  }

  @override
  List<Object?> get props => [targetUrl, code, error, message];
}
