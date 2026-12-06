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

  /// Mirrors `SourceRegistry.fromHost`: hosts compare through
  /// `normalizedHostOf` (lowercased, one leading `www.` stripped) and the
  /// script header's secondary `hosts` resolve too (issue #220 — the old
  /// exact `baseUrl`-host comparison matched neither). Delegates to the
  /// bound registry so there is one definition of host matching; before a
  /// registry is bound only the built-in MangaDex source resolves.
  static SourceExternal? fromHost(String host) {
    final registry = _registry;
    if (registry != null) return registry.fromHost(host);

    final normalized = normalizedHostOf('https://$host');
    if (normalized == null) return null;

    return _fallback.firstWhereOrNull(
      (e) => normalizedHostOf(e.baseUrl) == normalized,
    );
  }
}
