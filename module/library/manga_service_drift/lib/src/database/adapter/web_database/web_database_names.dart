/// Chooses the names of the web databases of one app database.
///
/// A web restore writes the backup into a new database and then stores its
/// name under [storageKey]; the app opens the stored name. The first database
/// has the plain [_base] name, and each restored copy is called
/// `<base>-restored-<stamp>`, where a higher stamp means a newer copy.
///
/// This file has no browser import, so VM tests can use it. The browser calls
/// are in `web_database.dart`.
class WebDatabaseNames {
  final String _base;

  const WebDatabaseNames(this._base);

  /// The `localStorage` key that holds the name of the active database.
  String get storageKey => '$_base.activeDatabase';

  /// The database to open for the [stored] name: [stored] itself, or the
  /// default name when nothing valid is stored.
  String active(String? stored) {
    return stored != null && _stamp(stored) != null ? stored : _base;
  }

  /// The name of the copy that a restore at [now] must create.
  ///
  /// It is always newer than the active database, also when the device clock
  /// went back, so [obsolete] never lists it.
  String next({required String? stored, required DateTime now}) {
    final time = now.millisecondsSinceEpoch;
    final current = _stamp(active(stored)) ?? _defaultStamp;
    return '$_restoredPrefix${time > current ? time : current + 1}';
  }

  /// The [existing] databases that are older than the active one and can be
  /// deleted at the time [now].
  ///
  /// Newer copies are not listed, because another tab may be writing them.
  /// The list is empty without a valid [stored] name, and also while the
  /// active copy is younger than [_keepReplaced] or the device clock is behind
  /// its stamp; a later start then cleans up.
  List<String> obsolete({
    required String? stored,
    required Iterable<String> existing,
    required DateTime now,
  }) {
    final current = _stamp(active(stored)) ?? _defaultStamp;
    final age = now.millisecondsSinceEpoch - current;
    if (age < _keepReplaced.inMilliseconds) return const [];
    return [
      for (final name in existing)
        if ((_stamp(name) ?? current) < current) name,
    ];
  }

  /// How long the replaced databases stay after a restore.
  ///
  /// The browser writes `localStorage` to disk some time after `setItem`
  /// returns (Chromium: 5 seconds or more). When it crashes before that, the
  /// next start finds the previous name, so that database must still exist.
  static const _keepReplaced = Duration(minutes: 10);

  /// The default database is older than every restored copy.
  static const _defaultStamp = -1;

  String get _restoredPrefix => '$_base-restored-';

  /// The age of the database [name], or null when it is not one of ours.
  int? _stamp(String name) {
    if (name == _base) return _defaultStamp;
    if (!name.startsWith(_restoredPrefix)) return null;
    final stamp = name.substring(_restoredPrefix.length);
    return RegExp(r'^\d+$').hasMatch(stamp) ? int.tryParse(stamp) : null;
  }
}
