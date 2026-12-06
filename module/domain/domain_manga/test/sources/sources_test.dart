// Tests for the Sources static facade's fromHost (issue #220): it must
// mirror SourceRegistry.fromHost — normalised hosts (www.-stripped,
// lowercased) and the script header's secondary hosts — by delegating to
// the bound registry. The unbound fallback resolves MangaDex only.
//
// Run: fvm flutter test test/sources/sources_test.dart
import 'package:domain_manga/src/sources/sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../mock/mock_sources.dart';

void main() {
  test('fromHost delegates to the bound registry (#220)', () {
    final registry = MockSourceRegistry();
    final source = mockScrapedSource(name: 'Manga Katana');
    when(() => registry.fromHost(any())).thenReturn(source);
    Sources.bind(registry);
    addTearDown(() => Sources.unbind(registry));

    // The host passes through verbatim — normalization and hosts matching
    // are the registry's job (covered by source_registry_test.dart); the
    // facade adds no comparison of its own.
    expect(Sources.fromHost('www.scraped.example.com')?.name, 'Manga Katana');
    verify(() => registry.fromHost('www.scraped.example.com')).called(1);
  });

  test('fromHost resolves MangaDex before a registry is bound', () {
    // No registry bound here (the delegation test unbinds in its
    // teardown): values falls back to [MangaDexSourceExternal] alone, and
    // the pre-bind comparison still normalises the host.
    expect(Sources.fromHost('www.mangadex.org')?.name, 'Manga Dex');
    expect(Sources.fromHost('mangadex.org')?.name, 'Manga Dex');
    expect(Sources.fromHost('scraped.example.com'), isNull);
  });
}
