/// Unit tests for [RequestQueue]: how fast requests to a host start, and how
/// many run at the same time (#332).
///
/// Usage:
/// Run via `fvm flutter test test/manager/request_queue_test.dart`.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:core_network/src/manager/request_queue.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mock/fake_time.dart';

void main() {
  /// Asks [queue] for a start time for each of [urls] at once and returns how
  /// many milliseconds each one waited. Create the queue inside the test: it
  /// takes the clock of the zone in which it is created.
  Future<List<int>> startTimes(RequestQueue queue, List<String> urls) {
    final watch = clock.stopwatch()..start();
    return Future.wait([
      for (final url in urls)
        queue
            .waitForStart(Uri.parse(url))
            .then((_) => watch.elapsedMilliseconds),
    ]);
  }

  testInFakeTime('the API starts 5 requests per second', () async {
    expect(
      await startTimes(RequestQueue(), List.filled(6, 'https://api.mangadex.org/manga')),
      [0, 200, 400, 600, 800, 1000],
    );
  });

  testInFakeTime('image addresses start 1.5 s apart and count for the API', () async {
    expect(
      await startTimes(RequestQueue(), [
        'https://api.mangadex.org/at-home/server/a',
        'https://api.mangadex.org/at-home/server/b',
        'https://api.mangadex.org/at-home/server/c',
        'https://api.mangadex.org/manga',
      ]),
      [0, 1500, 3000, 200],
    );
  });

  testInFakeTime('other hosts start 10 per second and do not wait for each other', () async {
    expect(
      await startTimes(RequestQueue(), [
        'https://uploads.mangadex.org/1.jpg',
        'https://uploads.mangadex.org/2.jpg',
        'https://uploads.mangadex.org/3.jpg',
        'https://node.mangadex.network/1.jpg',
        'https://cdn.asurascans.com/1.webp',
      ]),
      [0, 100, 200, 0, 0],
    );
  });

  testInFakeTime('a host that was idle starts at once', () async {
    final queue = RequestQueue();
    await startTimes(
      queue,
      List.filled(3, 'https://uploads.mangadex.org/1.jpg'),
    );
    await Future<void>.delayed(const Duration(seconds: 5));

    expect(
      await startTimes(queue, ['https://uploads.mangadex.org/2.jpg']),
      [0],
    );
  });

  testInFakeTime('a wait is reported with its end', () async {
    final waits = <(String, Duration)>[];
    final start = clock.now();
    final queue = RequestQueue(
      onWait: (uri, until) => waits.add((uri.path, until.difference(start))),
    );

    await startTimes(queue, [
      'https://uploads.mangadex.org/1.jpg',
      'https://uploads.mangadex.org/2.jpg',
    ]);

    expect(waits, [('/2.jpg', const Duration(milliseconds: 100))]);
  });

  group('requests at the same time', () {
    /// Asks [queue] to enter for each of [hosts] and returns the hosts that are in.
    (List<String>, List<void Function()>) enterAll(
      RequestQueue queue,
      List<String> hosts,
    ) {
      final entered = <String>[];
      final leaves = <void Function()>[];
      for (final host in hosts) {
        unawaited(
          queue.enter(Uri.parse('https://$host/1.jpg')).then((leave) {
            entered.add(host);
            leaves.add(leave);
          }),
        );
      }
      return (entered, leaves);
    }

    testInFakeTime('one for each source, whatever the host', () async {
      final queue = RequestQueue()
        ..sourceOf = (host) => switch (host) {
          'weebcentral.com' || 'temp.compsci88.com' => 'Weeb Central',
          _ => null,
        };

      final (entered, leaves) = enterAll(queue, [
        'weebcentral.com',
        'temp.compsci88.com',
        'cdn.asurascans.com',
        'asurascans.com',
      ]);
      await pumpEventQueue();
      expect(entered, ['weebcentral.com', 'cdn.asurascans.com']);

      leaves.first();
      await pumpEventQueue();
      expect(entered, [
        'weebcentral.com',
        'cdn.asurascans.com',
        'temp.compsci88.com',
      ]);
    });

    testInFakeTime('no limit for Manga Dex', () async {
      final hosts = [
        'api.mangadex.org',
        'api.mangadex.org',
        'uploads.mangadex.org',
        'uploads.mangadex.org',
        'node.mangadex.network',
        'node.mangadex.network',
      ];

      final (entered, _) = enterAll(RequestQueue(), hosts);
      await pumpEventQueue();

      expect(entered, hosts);
    });

    testInFakeTime('leaving twice frees one place', () async {
      final (entered, leaves) = enterAll(
        RequestQueue(),
        List.filled(3, 'asurascans.com'),
      );
      await pumpEventQueue();

      leaves.first();
      leaves.first();
      await pumpEventQueue();

      expect(entered, hasLength(2));
    });
  });

  test('domainOf drops the subdomains', () {
    expect(RequestQueue.domainOf('i1.mangakatana.com'), 'mangakatana.com');
    expect(RequestQueue.domainOf('mangakatana.com'), 'mangakatana.com');
    expect(RequestQueue.domainOf('10.0.2.2'), '10.0.2.2');
    expect(RequestQueue.domainOf('localhost'), 'localhost');
  });

  test('domainOf keeps the name before an ending of two parts (#379)', () {
    expect(RequestQueue.domainOf('m.site-a.co.uk'), 'site-a.co.uk');
    expect(RequestQueue.domainOf('img.cdn.site-a.co.uk'), 'site-a.co.uk');
    expect(RequestQueue.domainOf('site-a.co.uk'), 'site-a.co.uk');
    expect(RequestQueue.domainOf('www.site.com.br'), 'site.com.br');
    expect(RequestQueue.domainOf('i1.site.to'), 'site.to');
  });
}
