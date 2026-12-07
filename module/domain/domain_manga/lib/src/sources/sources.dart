// Static, read-only facade over the app's SourceRegistry (issue #115), for
// pure widgets and extensions that have no service-locator access (source
// icons in tiles, `Uri.source`). Domain code injects SourceRegistry instead.
//
// Usage:
//   Sources.bind(registry);        // DomainMangaRegistrar, once created
//   Sources.fromName('Asura Scans')?.iconUrl
//   Sources.fromHost(uri.host)
//   Sources.unbind(registry);      // when that registry is disposed
// Before a registry is bound (or after it is unbound) only the built-in
// MangaDex source resolves.
import 'package:collection/collection.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga_external/entity_manga_external.dart';

import '../manager/source_registry.dart';
import 'manga_dex_source_external.dart';

class Sources {
  static SourceRegistry? _registry;
  static final List<SourceExternal> _fallback = [MangaDexSourceExternal()];

  /// Makes [registry] the one every lookup reads from.
  static void bind(SourceRegistry registry) => _registry = registry;

  /// Forgets [registry] if it is the bound one (a newer binding is kept).
  static void unbind(SourceRegistry registry) {
    if (identical(_registry, registry)) _registry = null;
  }

  /// Current sources: MangaDex followed by the scripted ones.
  static List<SourceExternal> get values => _registry?.values ?? _fallback;

  static SourceExternal? fromName(String name) {
    return values.firstWhereOrNull((e) => e.name == name);
  }

  /// Mirrors `SourceRegistry.fromHost` over [values]: both the source's
  /// `baseUrl` and its script-header `hosts` compare through
  /// `normalizedHostOf` (lowercased, one leading `www.` stripped), so
  /// `www.`-prefixed and secondary hosts resolve like the moved-source
  /// predicate judges them (issue #220 — the old exact `baseUrl`-host
  /// comparison matched neither). Scans [values] directly, like [fromName]:
  /// test doubles stub `values`, not the registry's own lookup.
  static SourceExternal? fromHost(String host) {
    final normalized = normalizedHostOf('https://$host');
    if (normalized == null) return null;

    return values.firstWhereOrNull(
      (e) => {
        normalizedHostOf(e.baseUrl),
        ...e.hosts.map((h) => normalizedHostOf('https://$h')),
      }.contains(normalized),
    );
  }
}
