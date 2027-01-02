// AppLockManager: locks the app when the user leaves it, and asks for
// fingerprint, face or phone passcode at the start and at each return (#301).
// It keeps the setting of the user in the shared preferences.
//
// Usage: `await AppLockManager.create(...)` locks at once when the lock is on,
// and the lock page calls [AppLockManager.start] to open the first question;
// use it through ListenAppLockUseCase, UpdateAppLockUseCase, UnlockAppUseCase
// and RunOwnWindowUseCase, and call [AppLockManager.dispose] when its owner is
// torn down.
import 'package:core_analytics/core_analytics.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';
import 'package:rxdart/rxdart.dart';

import '../model/app_lock.dart';
import '../use_case/listen_app_lock_use_case.dart';
import '../use_case/run_own_window_use_case.dart';
import '../use_case/unlock_app_use_case.dart';
import '../use_case/update_app_lock_use_case.dart';

class AppLockManager
    with WidgetsBindingObserver
    implements
        ListenAppLockUseCase,
        UpdateAppLockUseCase,
        UnlockAppUseCase,
        RunOwnWindowUseCase {
  final SharedPreferencesAsync _storage;
  final LocalAuthentication _authentication;
  final LogBox _log;
  final DateTime Function() _clock;

  final BehaviorSubject<AppLock> _appLock;

  AppLifecycleState? _state = WidgetsBinding.instance.lifecycleState;

  /// Whether the lock page is there, see [start].
  bool _isStarted = false;

  /// Whether the question of the system is open.
  bool _isAsking = false;

  /// Whether this start or return already asked. A cancel must not open the
  /// question again.
  bool _hasAsked = false;

  bool _hasLeftWhileAsking = false;

  /// The open share and file windows of the app that covered no leave yet.
  final Set<Object> _ownWindows = {};

  /// When the user left the app through such a window.
  DateTime? _leftForOwnWindow;

  static const _ownWindowLimit = Duration(minutes: 1);

  static const _isEnabledKey = 'app_lock_enabled';

  /// Handled by MainActivity.kt and AppDelegate.swift.
  static const _preview = MethodChannel('com.robzimpulse.mangastash/preview');

  AppLockManager._({
    required this._storage,
    required this._authentication,
    required this._log,
    required this._clock,
    required bool isEnabled,
  }) : _appLock = BehaviorSubject.seeded(
         AppLock(isEnabled: isEnabled, isLocked: isEnabled),
       ) {
    WidgetsBinding.instance.addObserver(this);
    _updatePreview();
  }

  /// Loads the setting. With the lock on, the app is locked from the start.
  static Future<AppLockManager> create({
    required SharedPreferencesAsync storage,
    required LocalAuthentication authentication,
    required LogBox log,
    DateTime Function() clock = DateTime.timestamp,
  }) async {
    final isEnabled = await storage.getBool(_isEnabledKey) ?? false;
    return AppLockManager._(
      storage: storage,
      authentication: authentication,
      log: log,
      clock: clock,
      isEnabled: isEnabled && AppLock.isSupported,
    );
  }

  /// Stops locking and closes an open question. An answer that arrives later
  /// changes nothing.
  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    _isStarted = false;
    if (_isAsking) await _closeQuestion();
    await _appLock.close();
  }

  /// Else Android refuses the first question after a restart of the app (#366).
  /// Does nothing on an iPhone.
  Future<void> _closeQuestion() async {
    try {
      await _authentication.stopAuthentication();
    } catch (error) {
      _logFailure('$error');
    }
  }

  @override
  ValueStream<AppLock> get appLockStream => _appLock.stream;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final previous = _state;
    _state = state;
    if (!_appLock.value.isEnabled) return;
    // Not on Android: in split screen it is inactive and must stay visible.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      _add(isCovered: state != AppLifecycleState.resumed);
    }
    // `hidden` also comes on the way back, after `paused`.
    if (state == AppLifecycleState.hidden &&
        previous != AppLifecycleState.paused) {
      _onLeave();
    }
    if (state == AppLifecycleState.inactive &&
        previous == AppLifecycleState.hidden) {
      _onReturn();
    }
    if (state == AppLifecycleState.resumed) _askOnce();
  }

  void _onLeave() {
    if (_ownWindows.isEmpty) return _lock();
    // One window covers one leave: some never report their end, and the app
    // must not stay open because of them.
    _ownWindows.clear();
    _leftForOwnWindow = _clock();
  }

  void _onReturn() {
    final left = _leftForOwnWindow;
    if (left == null) return;
    _leftForOwnWindow = null;
    final away = _clock().difference(left);
    if (away.isNegative || away > _ownWindowLimit) _lock();
  }

  void _lock() {
    _add(isLocked: true);
    // The passcode page of older Android is a leave during the question. Only
    // the answer shows whether the user really left, see `unlockApp`.
    if (_isAsking) {
      _hasLeftWhileAsking = true;
    } else {
      _hasAsked = false;
    }
  }

  @override
  Future<T> runOwnWindow<T>(Future<T> Function() open) async {
    final window = Object();
    _ownWindows.add(window);
    try {
      return await open();
    } finally {
      _ownWindows.remove(window);
    }
  }

  @override
  Future<bool> canLock() async {
    try {
      return await _authentication.isDeviceSupported();
    } catch (error) {
      _logFailure('$error');
      return false;
    }
  }

  @override
  Future<void> updateAppLock({required bool isEnabled}) async {
    if (isEnabled == _appLock.value.isEnabled || _isAsking) return;
    if (isEnabled && await _ask('Turn on the app lock') != null) return;
    // One that never reported its end must not cover the first leave.
    _ownWindows.clear();
    // Publish before the write, so that leaving the app now already locks it.
    _add(isEnabled: isEnabled);
    _updatePreview();
    await _storage.setBool(_isEnabledKey, isEnabled);
  }

  @override
  void start() {
    _isStarted = true;
    if (_state == AppLifecycleState.resumed) _askOnce();
  }

  @override
  Future<void> unlockApp() async {
    if (_isAsking || !_appLock.value.isLocked) return;
    _hasAsked = true;
    _hasLeftWhileAsking = false;
    _add(failure: () => null);
    switch (await _ask('Unlock Mangastash')) {
      // Without a passcode nobody can answer, and the phone is open anyway.
      case null || LocalAuthExceptionCode.noCredentialsSet:
        _add(isLocked: false);
      // Android also reports the display going off as a cancel of the user, who
      // cannot cancel while the app is away.
      case LocalAuthExceptionCode.userCanceled when !_isAway:
        break;
      case LocalAuthExceptionCode.userCanceled ||
          LocalAuthExceptionCode.systemCanceled:
        if (!_hasLeftWhileAsking) return;
        _hasAsked = false;
        if (_state == AppLifecycleState.resumed) _askOnce();
      case LocalAuthExceptionCode.temporaryLockout ||
          LocalAuthExceptionCode.biometricLockout:
        _add(failure: () => AppLockFailure.tooManyTries);
      default:
        _add(failure: () => AppLockFailure.other);
    }
  }

  bool get _isAway =>
      _state == AppLifecycleState.hidden || _state == AppLifecycleState.paused;

  /// Asks when this start or return did not ask yet.
  void _askOnce() {
    if (_isStarted && !_hasAsked) unlockApp();
  }

  /// Opens the question of the system. Gives null after a success.
  Future<LocalAuthExceptionCode?> _ask(String reason) async {
    _isAsking = true;
    try {
      final isSuccess = await _authentication.authenticate(
        localizedReason: reason,
        // Else Android asks for one more tap after a face.
        sensitiveTransaction: false,
      );
      return isSuccess ? null : LocalAuthExceptionCode.unknownError;
    } on LocalAuthException catch (error) {
      _logFailure(error.code.name);
      return error.code;
    } catch (error) {
      _logFailure('$error');
      return LocalAuthExceptionCode.unknownError;
    } finally {
      _isAsking = false;
    }
  }

  /// Without `error`: LogBoxBridge sends a crash report for such an entry, and
  /// a cancel or a device without a passcode is not a crash.
  void _logFailure(String code) {
    _log.log(
      'The app lock got no answer',
      name: '$runtimeType',
      extra: {'code': code},
    );
  }

  /// Hides the app in the app switcher while the lock is on. The lock works
  /// without it, so an error is only logged.
  Future<void> _updatePreview() async {
    if (!AppLock.isSupported) return;
    try {
      await _preview.invokeMethod('setHidden', _appLock.value.isEnabled);
    } catch (error) {
      _log.log(
        'The app switcher still shows the app',
        name: '$runtimeType',
        extra: {'error': '$error'},
      );
    }
  }

  void _add({
    bool? isEnabled,
    bool? isLocked,
    bool? isCovered,
    ValueGetter<AppLockFailure?>? failure,
  }) {
    if (_appLock.isClosed) return;
    final value = _appLock.value;
    final next = AppLock(
      isEnabled: isEnabled ?? value.isEnabled,
      isLocked: isLocked ?? value.isLocked,
      isCovered: isCovered ?? value.isCovered,
      failure: failure == null ? value.failure : failure(),
    );
    if (next != value) _appLock.add(next);
  }
}
