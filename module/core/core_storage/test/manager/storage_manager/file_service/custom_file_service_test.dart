/// Unit tests for [CustomFileService].
///
/// Verifies that when [rejectHtml] is enabled, HTML responses (such as POWBlock challenge pages
/// or Cloudflare walls) are rejected and fall back to [HeadlessWebviewUseCase.image],
/// while image responses, responses without content-type, and services with [rejectHtml] disabled
/// continue using Dio. MangaDex images never use the webview (issue #205), and neither does a
/// site that gives no answer (issue #332).
///
/// Usage:
/// Run via `fvm flutter test test/manager/storage_manager/file_service/custom_file_service_test.dart`.
import 'dart:async';
import 'dart:typed_data';

import 'package:core_network/core_network.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/custom_file_service.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/dio_get_response.dart';
import 'package:core_storage/src/manager/storage_manager/file_service/image_base64_get_response.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:universal_io/io.dart';

class _MockHeadlessWebviewUseCase extends Mock
    implements HeadlessWebviewUseCase {}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter({this.headers, this.statusCode = 200, this.error});

  final Map<String, List<String>>? headers;
  final int statusCode;

  /// Thrown instead of a response, for example for a lost connection.
  final Object? error;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final error = this.error;
    if (error != null) throw error;
    return ResponseBody(
      Stream.value(Uint8List.fromList([1, 2, 3])),
      statusCode,
      headers: headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const testUrl = 'https://asurascans.com/covers/manga-1/cover.jpg';
  late _MockHeadlessWebviewUseCase webview;

  setUp(() {
    webview = _MockHeadlessWebviewUseCase();
    when(
      () => webview.image(any(), headers: any(named: 'headers')),
    ).thenAnswer(
      (_) async =>
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
  });

  test('rejectHtml: text/html falls back to webview', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(
      headers: {
        'content-type': ['text/html; charset=UTF-8'],
      },
    );

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
      rejectHtml: true,
    );

    final response = await service.get(testUrl);

    expect(response, isA<ImageBase64GetResponse>());
    verify(() => webview.image(testUrl, headers: any(named: 'headers'))).called(1);
  });

  test('rejectHtml: image/jpeg uses Dio', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(
      headers: {
        'content-type': ['image/jpeg'],
      },
    );

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
      rejectHtml: true,
    );

    final response = await service.get(testUrl);

    expect(response, isA<DioGetResponse>());
    verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
  });

  test('rejectHtml: missing content-type uses Dio', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(headers: null);

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
      rejectHtml: true,
    );

    final response = await service.get(testUrl);

    expect(response, isA<DioGetResponse>());
    verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
  });

  test('rejectHtml: unparseable content-type uses Dio', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(
      headers: {
        'content-type': ['image/jpeg; charset="x'],
      },
    );

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
      rejectHtml: true,
    );

    final response = await service.get(testUrl);

    expect(response, isA<DioGetResponse>());
    verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
  });

  test('withRejectHtml: guarded copy falls back for text/html', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(
      headers: {
        'content-type': ['text/html; charset=UTF-8'],
      },
    );

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
    ).withRejectHtml();

    final response = await service.get(testUrl);

    expect(response, isA<ImageBase64GetResponse>());
    verify(
      () => webview.image(testUrl, headers: any(named: 'headers')),
    ).called(1);
  });

  test('default (rejectHtml false): text/html uses Dio', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(
      headers: {
        'content-type': ['text/html; charset=UTF-8'],
      },
    );

    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
    );

    final response = await service.get(testUrl);

    expect(response, isA<DioGetResponse>());
    verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
  });

  test('a failed download falls back to webview', () async {
    final dio = Dio()..httpClientAdapter = _StubAdapter(statusCode: 404);
    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
    );

    expect(await service.get(testUrl), isA<ImageBase64GetResponse>());
  });

  test('a site that gives no answer is not opened in the webview (#332)', () async {
    final dio = Dio()
      ..httpClientAdapter = _StubAdapter(
        error: DioException.connectionTimeout(
          timeout: const Duration(seconds: 15),
          requestOptions: RequestOptions(path: testUrl),
        ),
      );
    final service = CustomFileService(
      dio: () => dio,
      headlessWebviewUseCase: () => webview,
    );

    await expectLater(service.get(testUrl), throwsA(isA<NetworkException>()));
    verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
  });

  group('MangaDex images never use the webview (#205)', () {
    const urls = [
      'https://cmdxd98sb0x3yprd.mangadex.network/data/hash/1.png',
      'https://uploads.mangadex.org/covers/manga-1/cover.jpg',
    ];

    Future<void> expectError(_StubAdapter adapter, Matcher matcher) async {
      final dio = Dio()..httpClientAdapter = adapter;
      final service = CustomFileService(
        dio: () => dio,
        headlessWebviewUseCase: () => webview,
        rejectHtml: true,
      );

      for (final url in urls) {
        await expectLater(service.get(url), throwsA(matcher), reason: url);
      }
      verifyNever(() => webview.image(any(), headers: any(named: 'headers')));
    }

    test('a refused page reports its status', () async {
      await expectError(
        _StubAdapter(statusCode: 404),
        isA<HttpStatusException>().having((e) => e.statusCode, 'status', 404),
      );
    });

    test('a lost connection is a NetworkException', () async {
      // JobManager sends no crash report for this type (issue #299).
      await expectError(
        _StubAdapter(error: const SocketException('offline')),
        isA<NetworkException>(),
      );
    });

    test('an HTML page is rejected', () async {
      await expectError(
        _StubAdapter(
          headers: {
            'content-type': ['text/html; charset=UTF-8'],
          },
        ),
        isA<HttpException>(),
      );
    });
  });
}
