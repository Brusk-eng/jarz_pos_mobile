import 'package:dio/dio.dart';

import '../../core/env/app_build_identity.dart';

/// Headers the non-POS apps (Staff, Studio, Courier) stamp on every request to
/// the ERP, so the server can judge each app against its own release floor.
///
/// They are deliberately NOT `X-Jarz-Build` / the POS platform header: that
/// pair is the POS floor, and a Staff or Studio build number is far below it,
/// so an old backend would answer 426 to every request.
const kAppHeader = 'X-Jarz-App';
const kAppBuildHeader = 'X-Jarz-App-Build';
const kAppPlatformHeader = 'X-Jarz-Platform';

/// Adds [kAppHeader], [kAppBuildHeader] and [kAppPlatformHeader].
///
/// A failure to read the build identity costs the build/platform headers, never
/// the request (the server treats an unidentified client as ungated).
class AppIdentityInterceptor extends Interceptor {
  AppIdentityInterceptor(this.app, {AppBuildIdentityLoader? loader})
    : _loader = loader ?? loadAppBuildIdentity;

  /// `staff` or `studio`.
  final String app;
  final AppBuildIdentityLoader _loader;
  Future<AppBuildIdentity>? _identity;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.headers[kAppHeader] = app;
    try {
      final identity = await (_identity ??= _loader());
      if (identity.buildNumber != null) {
        options.headers[kAppBuildHeader] = '${identity.buildNumber}';
      }
      options.headers[kAppPlatformHeader] = identity.platform;
    } catch (_) {
      _identity = null;
    }
    handler.next(options);
  }
}
