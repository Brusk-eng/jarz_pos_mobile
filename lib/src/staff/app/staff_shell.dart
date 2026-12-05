import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api/staff_api.dart';
import '../core/l10n/staff_strings.dart';
import '../core/session/staff_session.dart';
import '../features/auth/not_linked_screen.dart';
import '../features/notifications/staff_push.dart';

int _indexFor(String loc) {
  if (loc.startsWith('/schedule')) return 1;
  if (loc.startsWith('/tasks')) return 2;
  if (loc.startsWith('/requests')) return 3;
  if (loc.startsWith('/home') || loc.startsWith('/checkin')) return 0;
  return 4;
}

const _tabRoutes = ['/home', '/schedule', '/tasks', '/requests', '/more'];

/// Gate + bottom navigation. Shows "not linked" when the account has no Active
/// Employee, a retry when the bootstrap call failed.
class StaffShell extends ConsumerStatefulWidget {
  const StaffShell({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<StaffShell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<StaffShell> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() => ref.read(staffPushServiceProvider).start());
  }

  @override
  Widget build(BuildContext context) {
    final boot = ref.watch(staffBootstrapProvider);
    return boot.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e is StaffApiException && e.isNetwork
                  ? tr(context, 'No connection.', 'مفيش اتصال.')
                  : tr(context, 'Could not load your account.', 'معرفناش نحمّل حسابك.')),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => ref.invalidate(staffBootstrapProvider),
                child: Text(tr(context, 'Retry', 'إعادة المحاولة')),
              ),
            ],
          ),
        ),
      ),
      data: (b) {
        if (!b.linked) return const StaffNotLinkedScreen();
        final loc = GoRouterState.of(context).uri.path;
        return Scaffold(
          body: widget.child,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _indexFor(loc),
            onDestinationSelected: (i) => context.go(_tabRoutes[i]),
            destinations: [
              NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: tr(context, 'Home', 'الرئيسية')),
              NavigationDestination(icon: const Icon(Icons.calendar_month_outlined), selectedIcon: const Icon(Icons.calendar_month), label: tr(context, 'Schedule', 'الجدول')),
              NavigationDestination(icon: const Icon(Icons.task_alt_outlined), selectedIcon: const Icon(Icons.task_alt), label: tr(context, 'Tasks', 'المهام')),
              NavigationDestination(icon: const Icon(Icons.request_page_outlined), selectedIcon: const Icon(Icons.request_page), label: tr(context, 'Requests', 'الطلبات')),
              NavigationDestination(icon: const Icon(Icons.menu), label: tr(context, 'More', 'المزيد')),
            ],
          ),
        );
      },
    );
  }
}
