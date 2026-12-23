// The "restore already running" failure (issue #296): thrown by
// RestoreDatabaseUseCase, so the restore screen can say why it did nothing.
//
// Usage:
//   throw const RestoreRunningException();

/// A restore refused because another one is running or waits for the restart.
class RestoreRunningException implements Exception {
  const RestoreRunningException();

  @override
  String toString() => 'A restore is already running';
}
