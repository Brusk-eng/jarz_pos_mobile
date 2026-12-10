import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/shared/app_update/app_identity_interceptor.dart';
import 'package:jarz_pos/src/staff/core/api/staff_api.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_release_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Staff Dio stamps the app headers and never X-Jarz-Build', () async {
    dotenv.loadFromString(
      envString: 'ERP_BASE_URL=http://localhost\nFRAPPE_SITE=',
    );
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Jarz Staff',
      packageName: 'com.jarz.staff',
      version: '1.0.0',
      buildNumber: '42',
      buildSignature: '',
    );
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final adapter = RecordingAdapter(200, '{"message":{}}');
    c.read(staffDioProvider).httpClientAdapter = adapter;

    await c.read(staffDioProvider).get<dynamic>('/api/method/x');

    final h = adapter.seen.single.headers;
    expect(h[kAppHeader], 'staff');
    expect(h[kAppBuildHeader], '42');
    expect(h[kAppPlatformHeader], 'android');
    expect(h.containsKey(kBuildHeader), isFalse);
  });
}
