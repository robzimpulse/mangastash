import 'package:core_analytics/core_analytics.dart';
import 'package:intl/intl.dart';

extension ParseableDateStringExtension on String {
  static final List<DateFormat> _customFormats = [
    DateFormat('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\''),
    DateFormat('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''),
    DateFormat('MMMM dd yyyy'),
    DateFormat('MM/dd/yyyy'),
    DateFormat('MMMM d, yyyy', 'en_US'),
    DateFormat('MMM d, yyyy', 'en_US'),
  ];

  Future<DateTime?> asDateTime({required LogBox logbox}) {
    return _parseDateTime().then((e) {
      if (e == null) {
        logbox.log(
          'Failed Parsing Date ($this)',
          name: 'ParseableDateStringExtension',
        );
      }

      return e;
    });
  }

  Future<DateTime?> _parseDateTime() async {
    final input = trim();
    if (input.isEmpty) return null;

    // 1. Try ISO first (Fastest, no I/O needed)
    final isoResult = DateTime.tryParse(input);
    if (isoResult != null) return isoResult;

    // 2. Try Relative Date (e.g., "2 days ago", "last week", "Just now")
    final relativeDate = _parseRelativeDate(input);
    if (relativeDate != null) return relativeDate;

    // 3. Try Custom Formats
    for (final formatter in _customFormats) {
      try {
        return formatter.parseStrict(input).toUtc();
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  DateTime? _parseRelativeDate(String input) {
    final lowerInput = input.toLowerCase();

    if (lowerInput == 'yesterday') {
      return DateTime.now().subtract(const Duration(days: 1));
    }
    if (lowerInput == 'today' || lowerInput == 'just now') {
      return DateTime.now();
    }

    final regex = RegExp(
      r'^(?:(\d+|an?)\s+(sec|min|hour|day|week|month|year)[a-z]*\s+ago'
      r'|last\s+(week|month|year))$',
    );
    final match = regex.firstMatch(lowerInput);

    if (match != null) {
      // `a`, `an` and `last` stand for 1.
      final amount = int.tryParse(match.group(1) ?? '') ?? 1;
      final unit = match.group(2) ?? match.group(3)!;
      final now = DateTime.now();

      switch (unit) {
        case 'sec':
          return now.subtract(Duration(seconds: amount));
        case 'min':
          return now.subtract(Duration(minutes: amount));
        case 'hour':
          return now.subtract(Duration(hours: amount));
        case 'day':
          return now.subtract(Duration(days: amount));
        case 'week':
          return now.subtract(Duration(days: amount * 7));
        case 'month':
          return DateTime(now.year, now.month - amount, now.day);
        case 'year':
          return DateTime(now.year - amount, now.month, now.day);
      }
    }

    return null;
  }
}
