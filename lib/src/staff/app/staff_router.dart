import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/session/staff_session.dart';
import '../features/approvals/staff_approvals_screen.dart';
import '../features/attendance/attendance_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/checklists/staff_checklists_screen.dart';
import '../features/home/home_screen.dart';
import '../features/notifications/more_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/requests/staff_requests_screen.dart';
import '../features/schedule/schedule_screen.dart';
import '../features/tasks/staff_task_detail_screen.dart';
import '../features/tasks/staff_tasks_screen.dart';
import 'staff_shell.dart';

class _AuthRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final staffRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh();
  ref.listen(staffAuthProvider, (_, _) => refresh.ping());
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final status = ref.read(staffAuthProvider).status;
      final loc = state.uri.path;
      if (status == StaffAuthStatus.checking) return null;
      if (status == StaffAuthStatus.loggedOut) {
        return loc == '/login' ? null : '/login';
      }
      if (loc == '/login' || loc == '/') return '/home';
      if (loc == '/checkin') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const StaffLoginScreen()),
      ShellRoute(
        builder: (_, _, child) => StaffShell(child: child),
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const StaffHomeScreen()),
          GoRoute(path: '/schedule', builder: (_, _) => const StaffScheduleScreen()),
          GoRoute(path: '/tasks', builder: (_, _) => const StaffTasksScreen()),
          GoRoute(
            path: '/tasks/:name',
            builder: (_, s) => StaffTaskDetailScreen(name: s.pathParameters['name']!),
          ),
          GoRoute(path: '/requests', builder: (_, _) => const StaffRequestsScreen()),
          GoRoute(path: '/more', builder: (_, _) => const StaffMoreScreen()),
          GoRoute(path: '/checklists', builder: (_, _) => const StaffChecklistsScreen()),
          GoRoute(path: '/attendance', builder: (_, _) => const StaffAttendanceScreen()),
          GoRoute(path: '/approvals', builder: (_, _) => const StaffApprovalsScreen()),
          GoRoute(path: '/profile', builder: (_, _) => const StaffProfileScreen()),
        ],
      ),
    ],
    errorBuilder: (_, _) => const Scaffold(body: Center(child: CircularProgressIndicator())),
  );
  return router;
});
