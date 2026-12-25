import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/isolate_error_listener.dart';

/// Isolate entry point: sends back a port whose every message throws.
void _throwOnMessage(SendPort ready) {
  final port = RawReceivePort();
  port.handler = (Object? message) => throw StateError('$message');
  ready.send(port.sendPort);
}

void main() {
  test('attach replaces the previous listener', () async {
    final ready = ReceivePort();
    final isolate = await Isolate.spawn(
      _throwOnMessage,
      ready.sendPort,
      errorsAreFatal: false,
    );
    addTearDown(() => isolate.kill(priority: Isolate.immediate));
    final commands = await ready.first as SendPort;

    // Sends one message and returns once the isolate has reported its error.
    Future<void> raise() async {
      final probe = ReceivePort();
      isolate.addErrorListener(probe.sendPort);
      commands.send('boom');
      await probe.first;
      isolate.removeErrorListener(probe.sendPort);
      // The isolate answers after its reports to the other ports, so these
      // have arrived when the answer does.
      final answer = ReceivePort();
      isolate.ping(answer.sendPort);
      await answer.first;
    }

    final first = <Object>[];
    final second = <Object>[];
    final listener = IsolateErrorListener(isolate: isolate);
    listener.attach((error, _) => first.add(error));
    listener.attach((error, _) => second.add(error));

    await raise();

    expect(first, isEmpty);
    expect(second, hasLength(1));
    expect(second.single.toString(), 'Bad state: boom');

    listener.detach();
    await raise();

    expect(first, isEmpty);
    expect(second, hasLength(1));
  });
}
