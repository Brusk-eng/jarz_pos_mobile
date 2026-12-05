import 'package:package_info_plus/package_info_plus.dart';

/// Staff versions on its own line: `STAFF_VERSION` comes from the repo's
/// `staff_version.txt` through `--dart-define` (release plumbing), never from
/// POS release metadata. The build number comes from the package itself.
const String kStaffVersion = String.fromEnvironment('STAFF_VERSION');

Future<String> staffVersionLabel() async {
  var build = '';
  var pkgVersion = '';
  try {
    final info = await PackageInfo.fromPlatform();
    build = info.buildNumber;
    pkgVersion = info.version;
  } catch (_) {}
  final v = kStaffVersion.isNotEmpty ? kStaffVersion : pkgVersion;
  if (v.isEmpty && build.isEmpty) return '-';
  return build.isEmpty ? v : '$v ($build)';
}
