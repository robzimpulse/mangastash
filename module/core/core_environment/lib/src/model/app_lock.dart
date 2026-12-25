import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

/// Why the last question did not unlock the app. A cancel is not a failure.
enum AppLockFailure { tooManyTries, other }

/// The app lock of the Security page (#301) and what it does now.
///
/// Read it from `ListenAppLockUseCase`; `AppLockGate` hides the pages while
/// [isLocked] or [isCovered] is true.
class AppLock extends Equatable {
  const AppLock({
    this.isEnabled = false,
    this.isLocked = false,
    this.isCovered = false,
    this.failure,
  });

  /// Whether the user turned the lock on.
  final bool isEnabled;

  /// Whether the user must unlock the app before a page is shown.
  final bool isLocked;

  /// iPhone and iPad only: the app is not active, so its last picture must not
  /// be the library. Shows the icon, asks nothing.
  final bool isCovered;

  /// Of the last question, for the lock page.
  final AppLockFailure? failure;

  /// True on iPhone, iPad and Android. macOS and Windows: #315.
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  List<Object?> get props => [isEnabled, isLocked, isCovered, failure];
}
