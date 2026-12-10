import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// The server's verdict for one app build (`get_app_requirement`).
@immutable
class AppRequirement {
  const AppRequirement({
    required this.updateRequired,
    this.minimumBuild = 0,
    this.downloadUrl = '',
    this.message = '',
  });

  /// Every failure path: a broken check must never lock anyone out.
  static const none = AppRequirement(updateRequired: false);

  final bool updateRequired;
  final int minimumBuild;
  final String downloadUrl;
  final String message;
}

const kAppRequirementPath =
    '/api/method/jarz_pos.api.app_release.get_app_requirement';

int _asInt(Object? v) =>
    v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim()) ?? 0;

/// What a 426 body (or the check answer) says, with safe defaults.
AppRequirement requirementFromPayload(Map<dynamic, dynamic> p) =>
    AppRequirement(
      updateRequired: p['update_required'] == true,
      minimumBuild: _asInt(p['minimum_build']),
      downloadUrl: '${p['download_url'] ?? ''}'.trim(),
      message: '${p['message'] ?? ''}'.trim(),
    );

/// Asks the server whether [buildNumber] of [app] may still run. Never throws:
/// any non-200, non-map answer, `ok:false` or network error is
/// [AppRequirement.none] (an old backend that does not know `app` answers an
/// error, which means "let the user in").
Future<AppRequirement> fetchAppRequirement(
  Dio dio, {
  required String app,
  required String platform,
  required int? buildNumber,
}) async {
  try {
    final response = await dio.get<dynamic>(
      kAppRequirementPath,
      queryParameters: <String, dynamic>{
        'platform': platform,
        if (buildNumber != null) 'build_number': '$buildNumber',
        'app': app,
      },
    );
    if (response.statusCode != 200) return AppRequirement.none;
    final body = response.data;
    if (body is! Map) return AppRequirement.none;
    final payload = body['message'];
    if (payload is! Map) return AppRequirement.none;
    if (payload['ok'] == false) return AppRequirement.none;
    return requirementFromPayload(payload);
  } catch (_) {
    return AppRequirement.none;
  }
}
