/// Sends the requests of a [Dio] client in the order and at the speed that a
/// [RequestQueue] allows (#332).
///
/// It wraps the adapter and is not an interceptor, because only the adapter
/// sees the end of the body. The wait does not count for the connect timeout,
/// which starts in the wrapped adapter. Retries pass through the queue again.
///
/// Usage:
/// `dio.httpClientAdapter = QueuedHttpClientAdapter(dio.httpClientAdapter, queue);`
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'request_queue.dart';

class QueuedHttpClientAdapter implements HttpClientAdapter {
  QueuedHttpClientAdapter(this._inner, this._queue);

  final HttpClientAdapter _inner;
  final RequestQueue _queue;

  /// The last connection timeout of each host.
  final Map<String, DioException> _timeouts = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final host = options.uri.host;
    final before = _timeouts[host];
    final leave = await _queue.enter(options.uri);
    try {
      // The host could not be reached while this request waited. To try again
      // for each waiting request would take one timeout after the other.
      final error = _timeouts[host];
      if (error != null && !identical(error, before)) {
        // With its own options: a retry sends the options of the error.
        throw error.copyWith(requestOptions: options);
      }

      await _queue.waitForStart(options.uri);
      final ResponseBody body;
      try {
        body = await _inner.fetch(options, requestStream, cancelFuture);
      } on DioException catch (error) {
        // Any other error can be the fault of this one address.
        if (error.type == DioExceptionType.connectionTimeout) {
          _timeouts[host] = error;
        }
        rethrow;
      }
      body.stream = _untilEnd(body.stream, leave);
      return body;
    } catch (_) {
      leave();
      rethrow;
    }
  }

  /// Passes [body] on and calls [leave] when it ends, fails or is cancelled.
  /// Dio reads every body, also one that nobody asked for.
  Stream<Uint8List> _untilEnd(
    Stream<Uint8List> body,
    void Function() leave,
  ) {
    late final StreamSubscription<Uint8List> subscription;
    late final StreamController<Uint8List> controller;
    controller = StreamController(
      sync: true,
      onListen: () {
        subscription = body.listen(
          controller.add,
          onError: controller.addError,
          onDone: () {
            leave();
            controller.close();
          },
        );
      },
      onPause: () => subscription.pause(),
      onResume: () => subscription.resume(),
      // Dio cancels at the first error too.
      onCancel: () {
        leave();
        subscription.cancel();
      },
    );
    return controller.stream;
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}
