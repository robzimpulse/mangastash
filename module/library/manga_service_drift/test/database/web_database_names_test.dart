/// Tests for the names of the web databases: which one is active, what a
/// restore calls its new copy, and which old copies the cleanup may delete.
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_service_drift/src/database/adapter/web_database/web_database_names.dart';

void main() {
  const base = 'mangastash-local';
  const names = WebDatabaseNames(base);

  /// The name of a restored copy with [stamp].
  String restored(Object stamp) => '$base-restored-$stamp';

  /// Values that no restore writes to the storage key.
  final damaged = ['', 'other', restored(''), restored('1x')];

  test('the storage key belongs to the base name', () {
    expect(names.storageKey, 'mangastash-local.activeDatabase');
  });

  test('no stored name opens the default', () {
    expect(names.active(null), base);
  });

  test('a restored name is used', () {
    expect(
      names.active('mangastash-local-restored-100'),
      'mangastash-local-restored-100',
    );
  });

  test('a damaged name opens the default', () {
    for (final stored in damaged) {
      expect(names.active(stored), base, reason: '"$stored"');
    }
  });

  final now = DateTime.fromMillisecondsSinceEpoch(200);

  test('next uses the time', () {
    expect(names.next(stored: null, now: now), restored(200));
  });

  test('next is newer when the clock went back', () {
    expect(names.next(stored: restored(500), now: now), restored(501));
  });

  /// The time [minutes] after a restore with the stamp 500.
  DateTime after({required int minutes}) {
    return DateTime.fromMillisecondsSinceEpoch(500 + minutes * 60 * 1000);
  }

  test('obsolete lists only older names', () {
    expect(
      names.obsolete(
        stored: restored(500),
        existing: [
          base,
          restored(9),
          restored(500),
          restored(501),
          'mangastash-local-other',
          'lfs.db',
        ],
        now: after(minutes: 60),
      ),
      [base, restored(9)],
    );
  });

  test('nothing is obsolete just after a restore', () {
    expect(
      names.obsolete(
        stored: restored(500),
        existing: [base, restored(9)],
        now: after(minutes: 10).subtract(const Duration(milliseconds: 1)),
      ),
      isEmpty,
    );
  });

  test('older names are obsolete 10 minutes after a restore', () {
    expect(
      names.obsolete(
        stored: restored(500),
        existing: [base, restored(9)],
        now: after(minutes: 10),
      ),
      [base, restored(9)],
    );
  });

  test('nothing is obsolete when the clock went back', () {
    expect(
      names.obsolete(
        stored: restored(500),
        existing: [base, restored(9)],
        now: after(minutes: -60),
      ),
      isEmpty,
    );
  });

  test('nothing is obsolete without a stored name', () {
    for (final stored in [null, base, ...damaged]) {
      expect(
        names.obsolete(
          stored: stored,
          existing: [base, restored(9)],
          now: after(minutes: 60),
        ),
        isEmpty,
        reason: '"$stored"',
      );
    }
  });
}
