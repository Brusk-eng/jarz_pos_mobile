import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/core/env/env.dart';
import 'src/staff/app/staff_app.dart';
import 'src/staff/core/l10n/staff_strings.dart';

/// Entry point of Jarz Staff (employee self-service).
///
///   flutter run -t lib/main_staff.dart --dart-define=ENV=staging
///
/// Versions on its own line (`STAFF_VERSION`), and wires none of the POS
/// force-update gate, update channels, Shorebird or release metadata.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await loadEnv();
  } catch (_) {
    // Continue with compile-time defines only, as the POS app does.
  }
  final locale = await loadStaffLocale();
  runApp(
    ProviderScope(
      overrides: [staffInitialLocaleProvider.overrideWithValue(locale)],
      child: const StaffApp(),
    ),
  );
}
