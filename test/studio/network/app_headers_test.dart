import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/offline/offline_queue.dart';
import 'package:jarz_pos/src/core/session/session_manager.dart';
import 'package:jarz_pos/src/features/auth/data/auth_repository.dart';
import 'package:jarz_pos/src/shared/app_update/app_identity_interceptor.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../helpers/mock_services.dart';
import '../../staff/app_update/app_release_test_utils.dart';

/// Studio sends X-Jarz-App / -Build / -Platform on every ERP call, including
/// the POS auth repository's (login, logout) and the Studio API's own Dio, and
/// still never the POS X-Jarz-Build.
void main() {
  setUp(() {
    dotenv.loadFromString(
      envString: 'ERP_BASE_URL=http://localhost\nFRAPPE_SITE=',
    );
    PackageInfo.setMockInitialValues(
      appName: 'Jarz Studio',
      packageName: 'com.jarz.studio',
      version: '1.0.0',
      buildNumber: '77',
      buildSignature: '',
    );
  });

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        sessionManagerProvider.overrideWithValue(MockSessionManager()),
        offlineQueueProvider.overrideWithValue(MockOfflineQueue()),
        ...studioRootOverrides(),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  void expectStudioHeaders(RecordingAdapter a) {
    expect(a.seen, isNotEmpty);
    for (final o in a.seen) {
      expect(o.headers[kAppHeader], 'studio', reason: o.path);
      expect(o.headers[kAppBuildHeader], '77', reason: o.path);
      expect(o.headers[kAppPlatformHeader], 'android', reason: o.path);
      expect(o.headers.containsKey(kBuildHeader), isFalse, reason: o.path);
    }
  }

  test(
    'POS auth repository calls made by Studio carry the app headers',
    () async {
      final c = container();
      final adapter = RecordingAdapter(200, '{"message":"Logged In"}');
      c.read(dioProvider).httpClientAdapter = adapter;
      final repo = c.read(authRepositoryProvider);
      await repo.login('ali', 'x');
      await repo.logout();
      expectStudioHeaders(adapter);
    },
  );

  test('the Studio API Dio carries the app headers', () async {
    final c = container();
    final adapter = RecordingAdapter(200, '{"message":{}}');
    final dio = c.read(studioDioProvider)..httpClientAdapter = adapter;
    await dio.get<dynamic>('/api/method/jarz_social.api.studio.session.me');
    expectStudioHeaders(adapter);
  });
}
