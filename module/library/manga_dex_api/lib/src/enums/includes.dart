enum Include {
  coverArt('cover_art'),
  author('author'),
  artist('artist'),
  tag('tag'),
  creator('creator'),
  scanlationGroup('scanlation_group'),
  manga('manga'),
  user('user');

  final String rawValue;

  const Include(this.rawValue);

  /// The value whose [Include.rawValue] is [rawValue], or null for a
  /// relationship type this app does not know.
  static Include? tryFromRawValue(String rawValue) {
    for (final value in Include.values) {
      if (value.rawValue == rawValue) return value;
    }
    return null;
  }
}
