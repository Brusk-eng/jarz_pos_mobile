import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jarz_pos/src/core/env/app_build_identity.dart';
import 'package:jarz_pos/src/features/about/data/about_release_info_repository.dart';
import 'package:jarz_pos/src/features/update_channel/data/update_channel.dart';
import 'package:jarz_pos/src/shared/app_update/app_release_host.dart';

/// Answers every request with [status] / [body] and records what it was sent.
class RecordingAdapter implements HttpClientAdapter {
  RecordingAdapter(this.status, this.body);
  int status;
  String body;
  final seen = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const updateRequiredBody =
    '{"message":{"update_required":true,"minimum_build":120,'
    '"download_url":"https://erp.example/staff/download/","message":"",'
    '"app":"staff"}}';

Dio dioWith(RecordingAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = adapter;

AppBuildIdentity identity(String platform, {int build = 100}) =>
    AppBuildIdentity(
      platform: platform,
      buildNumber: build,
      version: '1.0.0+$build',
    );

class FakeShorebird implements ShorebirdUpdateGateway {
  FakeShorebird(this.statuses);
  final List<ShorebirdPatchStatus> statuses;
  int reads = 0;
  int downloads = 0;

  @override
  Future<ShorebirdDiagnostics> readStatus({required PatchTrack track}) async {
    final i = reads < statuses.length ? reads : statuses.length - 1;
    reads++;
    return ShorebirdDiagnostics(status: statuses[i]);
  }

  @override
  Future<bool> downloadUpdate({required PatchTrack track}) async {
    downloads++;
    return true;
  }
}

Widget hostApp({
  required Dio dio,
  required AppBuildIdentity id,
  ShorebirdUpdateGateway? shorebird,
  bool enabled = true,
  Locale locale = const Locale('en'),
  Future<bool> Function(Uri)? openUrl,
  VoidCallback? processExit,
  DateTime Function()? now,
}) {
  final dioProvider = Provider<Dio>((ref) => dio);
  return ProviderScope(
    child: MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AppReleaseHost(
        app: 'staff',
        dioProvider: dioProvider,
        enabled: enabled,
        identityLoader: () async => id,
        shorebird:
            shorebird ?? FakeShorebird([ShorebirdPatchStatus.unavailable]),
        openUrl: openUrl,
        processExit: processExit,
        now: now,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const Scaffold(body: Text('the app')),
    ),
  );
}
