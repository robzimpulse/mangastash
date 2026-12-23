// DateDisplayManager: keeps the date setting of the user in the shared
// preferences (#120). Use it through ListenDateDisplayUseCase and
// UpdateDateDisplayUseCase.
import 'package:collection/collection.dart';
import 'package:core_storage/core_storage.dart';
import 'package:rxdart/rxdart.dart';

import '../model/date_display.dart';
import '../use_case/listen_date_display_use_case.dart';
import '../use_case/update_date_display_use_case.dart';

class DateDisplayManager
    implements ListenDateDisplayUseCase, UpdateDateDisplayUseCase {
  final SharedPreferencesAsync _storage;

  final BehaviorSubject<DateDisplay> _dateDisplayStream;

  static const _isRelativeKey = 'is_relative_timestamp';

  static const _formatKey = 'date_format';

  DateDisplayManager._({
    required this._storage,
    required DateDisplay initialDateDisplay,
  }) : _dateDisplayStream = BehaviorSubject.seeded(initialDateDisplay);

  /// Loads the setting. A missing or unknown stored value gives the default.
  static Future<DateDisplayManager> create({
    required SharedPreferencesAsync storage,
  }) async {
    final isRelative = await storage.getBool(_isRelativeKey);
    final format = await storage.getString(_formatKey);
    return DateDisplayManager._(
      storage: storage,
      initialDateDisplay: const DateDisplay().copyWith(
        isRelative: isRelative,
        format: DateDisplayFormat.values.firstWhereOrNull(
          (e) => e.name == format,
        ),
      ),
    );
  }

  @override
  ValueStream<DateDisplay> get dateDisplayStream => _dateDisplayStream.stream;

  @override
  Future<void> updateDateDisplay({
    bool? isRelative,
    DateDisplayFormat? format,
  }) async {
    // Publish before the writes, so that a second quick change starts from
    // this one.
    _dateDisplayStream.add(
      _dateDisplayStream.value.copyWith(isRelative: isRelative, format: format),
    );
    if (isRelative != null) await _storage.setBool(_isRelativeKey, isRelative);
    if (format != null) await _storage.setString(_formatKey, format.name);
  }
}
