import 'package:rxdart/rxdart.dart';

import '../model/app_lock.dart';

/// Gives the state of the app lock, now and at each change (#301).
abstract class ListenAppLockUseCase {
  ValueStream<AppLock> get appLockStream;
}
