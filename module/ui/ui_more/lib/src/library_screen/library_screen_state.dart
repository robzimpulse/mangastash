import 'package:domain_manga/domain_manga.dart';
import 'package:equatable/equatable.dart';

/// State of the Library settings page (#299).
class LibraryScreenState extends Equatable {
  /// The automatic update of the library.
  final LibraryUpdateSetting setting;

  const LibraryScreenState({this.setting = const LibraryUpdateSetting()});

  @override
  List<Object?> get props => [setting];

  /// This state with the given values changed.
  LibraryScreenState copyWith({LibraryUpdateSetting? setting}) {
    return LibraryScreenState(setting: setting ?? this.setting);
  }
}
