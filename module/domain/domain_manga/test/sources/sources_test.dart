// Tests for the Sources static facade's fromHost (issue #220): it must
// mirror SourceRegistry.fromHost — normalised hosts (www.-stripped,
// lowercased) and the script header's secondary hosts — by scanning
// [values], exactly like fromName scans values by name. The unbound
// fallback resolves MangaDex only.
//
// Run: fvm flutter test test/sources/sources_test.dart
import 'package:domain_manga/src/sources/manga_dex_source_external.dart';
import 'package:domain_manga/src/sources/sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../mock/mock_sources.dart';

void main() {
  test('fromHost normalises hosts and matches them over values (#220)', () {
    final registry = MockSourceRegistry();
    final source = mockScrapedSource(name: 'Manga Katana');
    when(() => registry.values).thenReturn([
      MangaDexSourceExternal(),
      source,
    ]);
    Sources.bind(registry);
    addTearDown(() => Sources.unbind(registry));

    // Exact base-url host.
    expect(Sources.fromHost('scraped.example.com')?.name, 'Manga Katana');
    // www.-stripped and lowercased.
    expect(Sources.fromHost('www.scraped.example.com')?.name, 'Manga Katana');
    expect(Sources.fromHost('SCRAPED.EXAMPLE.COM')?.name, 'Manga Katana');
    expect(Sources.fromHost('mangadex.org')?.name, 'Manga Dex');
    expect(Sources.fromHost('unknown.example'), isNull);
  });

  test('fromHost resolves MangaDex before a registry is bound', () {
    // No registry bound here (the values test unbinds in its teardown):
    // values falls back to [MangaDexSourceExternal] alone, and the
    // pre-bind comparison still normalises the host.
    expect(Sources.fromHost('www.mangadex.org')?.name, 'Manga Dex');
    expect(Sources.fromHost('mangadex.org')?.name, 'Manga Dex');
    expect(Sources.fromHost('scraped.example.com'), isNull);
  });
}
