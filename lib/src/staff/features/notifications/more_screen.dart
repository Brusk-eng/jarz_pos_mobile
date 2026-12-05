import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/staff_strings.dart';
import '../../core/session/staff_session.dart';

/// "More" tab: Checklists, Attendance, Approvals (approvers only), Profile.
class StaffMoreScreen extends ConsumerWidget {
  const StaffMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boot = ref.watch(staffBootstrapProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'More', 'المزيد'))),
      body: ListView(
        children: [
          _tile(context, Icons.checklist, tr(context, 'Checklists', 'قوائم المتابعة'), '/checklists'),
          _tile(context, Icons.fact_check, tr(context, 'Attendance', 'الحضور'), '/attendance'),
          if (boot?.isApprover ?? false)
            _tile(context, Icons.approval, tr(context, 'Approvals', 'الموافقات'), '/approvals'),
          _tile(context, Icons.person, tr(context, 'Profile and language', 'حسابي واللغة'), '/profile'),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String label, String route) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(route),
    );
  }
}
