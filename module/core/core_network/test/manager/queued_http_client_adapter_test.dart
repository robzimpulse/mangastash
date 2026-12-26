/// Unit tests for [QueuedHttpClientAdapter]: a source gets one request at a
/// time, until its body has ended, and a host that gives no answer does not
/// hold up the waiting requests one after the other (#332).
///
/// Usage:
/// Run via `fvm flutter test test/manager/queued_http_client_adapter_test.dart`.
import 'dart:async';
import 'dart:typed_data';

import 'package:core_network/src/manager/queued_http_client_adapter.dart';
import 'package:core_network/src/manager/request_queue.dart';
import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mock/fake_time.dart';

/// Records the path of each request and answers with [onFetch].
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.onFetch);

  final Future<ResponseBody> Function(RequestOptions options) onFetch;
  final List<String> sent = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    sent.add(options.uri.path);
    return onFetch(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  final asStream = Options(responseType: ResponseType.stream);

  /// A client whose requests go through the queue to an adapter that answers
  /// with [onFetch].
  (Dio, _RecordingAdapter) create(
    Future<ResponseBody> Function(RequestOptions options) onFetch,
  ) {
    final adapter = _RecordingAdapter(onFetch);
    final dio = Dio(BaseOptions(baseUrl: 'https://site.com'));
    dio.httpClientAdapter = QueuedHttpClientAdapter(adapter, RequestQueue());
    return (dio, adapter);
  }

  /// Lets a second pass, longer than any wait of the queue in these tests.
  Future<void> aSecond() => Future<void>.delayed(const Duration(seconds: 1));

  testInFakeTime('the next request starts after the body has ended', () async {
    final body = StreamController<Uint8List>();
    final (dio, adapter) = create(
      (options) async => options.path == '/1'
          ? ResponseBody(body.stream, 200)
          : ResponseBody.fromBytes(bytes, 200),
    );

    final first = dio.get<List<int>>(
      '/1',
      options: Options(responseType: ResponseType.bytes),
    );
    final second = dio.get<ResponseBody>('/2', options: asStream);
    body.add(bytes);
    await aSecond();
    expect(adapter.sent, ['/1']);

    await body.close();
    expect((await first).data, bytes);
    await second;
    expect(adapter.sent, ['/1', '/2']);
  });

  testInFakeTime('an answer that nobody reads does not block the source', () async {
    final (dio, adapter) = create(
      (_) async => ResponseBody(Stream.value(bytes), 200),
    );

    await Future.wait([
      dio.get<ResponseBody>('/1', options: asStream),
      dio.get<ResponseBody>('/2', options: asStream),
    ]);

    expect(adapter.sent, ['/1', '/2']);
  });

  testInFakeTime('no answer fails all waiting requests, each with its own address', () async {
    final (dio, adapter) = create((options) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      throw DioException.connectionTimeout(
        timeout: const Duration(milliseconds: 300),
        requestOptions: options,
      );
    });
    dio.interceptors.add(
      RetryInterceptor(
        dio: dio,
        retries: 1,
        retryDelays: const [Duration(milliseconds: 50)],
      ),
    );

    final failed = await Future.wait([
      for (var i = 0; i < 10; i++)
        dio
            .get<Object>('/$i')
            .then((_) => 'answered')
            .onError<DioException>((error, _) => error.requestOptions.path),
    ]);

    // One request for each attempt: the first one tells that the site is gone.
    expect(adapter.sent, ['/0', '/0']);
    expect(failed, [for (var i = 0; i < 10; i++) '/$i']);
  });

  testInFakeTime('no answer does not fail another host of the source', () async {
    final (dio, adapter) = create((options) async {
      if (options.uri.host == 'site.com') {
        return ResponseBody.fromBytes(bytes, 200);
      }
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no answer',
      );
    });

    final first = expectLater(
      dio.get<ResponseBody>('https://cdn.site.com/1', options: asStream),
      throwsA(isA<DioException>()),
    );
    final second = await dio.get<ResponseBody>('/2', options: asStream);
    await first;

    expect(second.statusCode, 200);
    expect(adapter.sent, ['/1', '/2']);
  });

  testInFakeTime('a refused request does not fail the others', () async {
    final (dio, adapter) = create(
      (options) async => ResponseBody.fromBytes(
        bytes,
        options.path == '/1' ? 403 : 200,
      ),
    );

    final first = expectLater(
      dio.get<ResponseBody>('/1', options: asStream),
      throwsA(isA<DioException>()),
    );
    final second = await dio.get<ResponseBody>('/2', options: asStream);
    await first;

    expect(second.statusCode, 200);
    expect(adapter.sent, ['/1', '/2']);
  });

  /// The first request breaks as [onFirst] says; the second one must be sent.
  Future<void> expectSourceIsFree(
    Future<ResponseBody> Function(RequestOptions options) onFirst,
  ) async {
    final (dio, adapter) = create(
      (options) => options.path == '/1'
          ? onFirst(options)
          : Future.value(ResponseBody.fromBytes(bytes, 200)),
    );
    dio.options.receiveTimeout = const Duration(seconds: 3);

    final first = expectLater(
      dio.get<List<int>>(
        '/1',
        options: Options(responseType: ResponseType.bytes),
      ),
      throwsA(isA<DioException>()),
    );
    await dio.get<ResponseBody>('/2', options: asStream);
    await first;

    expect(adapter.sent, ['/1', '/2']);
  }

  testInFakeTime('an error in the body frees the source', () {
    return expectSourceIsFree(
      (_) async => ResponseBody(Stream.error(Exception('reset')), 200),
    );
  });

  testInFakeTime('a body that stops frees the source after the timeout', () {
    return expectSourceIsFree((_) async {
      final body = StreamController<Uint8List>()..add(bytes);
      return ResponseBody(body.stream, 200);
    });
  });

  testInFakeTime('an error of another type frees the source', () {
    return expectSourceIsFree((_) async => throw StateError('broken'));
  });
}
