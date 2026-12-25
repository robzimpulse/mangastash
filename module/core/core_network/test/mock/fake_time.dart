// Runs a test on a fake clock, so its waits and timeouts take no real time
// and do not depend on how busy the machine is (#272).
//
// Usage: write `testInFakeTime('...', () async { ... })` in place of `test`.
// Measure time with `clock.stopwatch()` from `package:clock`: a `Stopwatch`
// reads the real clock, so a limit checked with it always holds. Real files,
// processes and platform channels without a mock handler never answer on a
// fake clock.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake time after which a test counts as hung. Shorter than the 30 s that
/// some tests use as a time limit that must never be reached.
const _limit = Duration(seconds: 20);

/// Declares the test [description] and runs [body] on a fake clock, which
/// moves on until [body] ends. Fails if that takes more than [_limit].
void testInFakeTime(String description, Future<void> Function() body) {
  test(description, () {
    fakeAsync((async) {
      const step = Duration(milliseconds: 1);
      var isDone = false;
      (Object, StackTrace)? error;
      Future<void> run() async {
        try {
          await body();
        } catch (e, st) {
          error = (e, st);
        }
        isDone = true;
      }

      unawaited(run());
      async.flushMicrotasks();
      while (!isDone && async.elapsed < _limit) {
        async.elapse(step);
      }

      if (error case (final e, final st)) Error.throwWithStackTrace(e, st);
      expect(isDone, isTrue, reason: 'still waiting after $_limit');
    });
  });
}
