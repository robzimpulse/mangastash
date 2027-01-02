import 'package:core_environment/core_environment.dart';

/// The version of the app as the user reads it.
extension PackageInfoExtension on PackageInfo {
  /// For example "1.2.3 (45)", or "1.2.3" on web, which has no build number.
  String get versionText {
    return [version, if (buildNumber.isNotEmpty) '($buildNumber)'].join(' ');
  }
}
