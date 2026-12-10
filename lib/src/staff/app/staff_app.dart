import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_update/app_release_host.dart';
import '../core/api/staff_api.dart' show staffDioProvider;
import '../core/l10n/staff_strings.dart';
import '../core/session/staff_session.dart';
import '../core/theme/staff_theme.dart';
import '../features/notifications/staff_push.dart';
import 'staff_router.dart';

class StaffApp extends ConsumerStatefulWidget {
  const StaffApp({super.key});
  @override
  ConsumerState<StaffApp> createState() => _StaffAppState();
}

class _StaffAppState extends ConsumerState<StaffApp> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(staffAuthProvider.notifier).restore(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(staffLocaleProvider);
    final router = ref.watch(staffRouterProvider);
    final auth = ref.watch(staffAuthProvider);
    ref.listen<String?>(staffPushRouteProvider, (_, route) {
      if (route != null) {
        router.go(route);
        ref.read(staffPushRouteProvider.notifier).state = null;
      }
    });
    if (auth.status == StaffAuthStatus.checking) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildStaffTheme(),
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: _releaseHost,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return MaterialApp.router(
      title: 'Jarz Staff',
      debugShowCheckedModeBanner: false,
      theme: buildStaffTheme(),
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: _releaseHost,
    );
  }

  /// Force-update gate + Shorebird patch prompt, above login and every route.
  Widget _releaseHost(BuildContext context, Widget? child) => AppReleaseHost(
    app: 'staff',
    dioProvider: staffDioProvider,
    child: child ?? const SizedBox.shrink(),
  );
}
