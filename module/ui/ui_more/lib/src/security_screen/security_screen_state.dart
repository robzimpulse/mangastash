import 'package:equatable/equatable.dart';

/// State of the Security settings page (#301).
class SecurityScreenState extends Equatable {
  /// Whether the app lock is on.
  final bool isEnabled;

  /// Whether the device has a passcode, a fingerprint or a face.
  final bool canLock;

  const SecurityScreenState({this.isEnabled = false, this.canLock = true});

  @override
  List<Object?> get props => [isEnabled, canLock];

  /// This state with the given values changed.
  SecurityScreenState copyWith({bool? isEnabled, bool? canLock}) {
    return SecurityScreenState(
      isEnabled: isEnabled ?? this.isEnabled,
      canLock: canLock ?? this.canLock,
    );
  }
}
