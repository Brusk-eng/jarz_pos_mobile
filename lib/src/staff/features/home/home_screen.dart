import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../../core/session/staff_session.dart';
import '../checkin/checkin_card.dart';
import '../checkin/checkin_providers.dart';

/// Counts for the "Today" strip. Best effort: a failure shows "-".
final staffTodayCountsProvider =
    FutureProvider.autoDispose<({int? tasks, int? checklist})>((ref) async {
      final api = ref.watch(staffApiProvider);
      Future<int?> tasks() async {
        try {
          final j = await api.get('jarz_pos.api.staff.get_my_tasks');
          final list = _firstList(j, const ['tasks', 'rows', 'items', 'data']);
          if (list == null) return null;
          return list.where((t) {
            final s = t is Map ? '${t['status']}'.toLowerCase() : '';
            return s != 'done' && s != 'completed' && s != 'cancelled';
          }).length;
        } catch (_) {
          return null;
        }
      }

      Future<int?> checklist() async {
        try {
          // get_my_checklist is POST-only on the backend.
          final j = await api.post('jarz_pos.api.checklists.get_my_checklist');
          final counts = j['counts'];
          if (counts is Map && counts['pending'] is num) {
            return (counts['pending'] as num).toInt();
          }
          final list = [
            ...(j['items'] is List ? j['items'] as List : const []),
            ...(j['person_items'] is List ? j['person_items'] as List : const []),
          ];
          if (j['items'] == null && j['person_items'] == null) return null;
          return list.where((t) => t is Map && t['status'] == 'Pending').length;
        } catch (_) {
          return null;
        }
      }

      final r = await Future.wait([tasks(), checklist()]);
      return (tasks: r[0], checklist: r[1]);
    });

List? _firstList(Map<String, dynamic> j, List<String> keys) {
  for (final k in keys) {
    final v = j[k];
    if (v is List) return v;
  }
  return null;
}

class StaffHomeScreen extends ConsumerStatefulWidget {
  const StaffHomeScreen({super.key});

  @override
  ConsumerState<StaffHomeScreen> createState() => _HomeState();
}

class _HomeState extends ConsumerState<StaffHomeScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(staffCheckinStateProvider);
      ref.invalidate(staffTodayCountsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final boot = ref.watch(staffBootstrapProvider).valueOrNull;
    final counts = ref.watch(staffTodayCountsProvider).valueOrNull;
    final name = boot?.displayName ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Jarz Staff', 'جارز ستاف'))),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(staffCheckinStateProvider);
          ref.invalidate(staffTodayCountsProvider);
          try {
            await ref.read(staffCheckinStateProvider.future);
          } catch (_) {}
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (name.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  tr(context, 'Hello, $name', 'أهلًا، $name'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            const StaffCheckinCard(),
            const SizedBox(height: 16),
            Text(
              tr(context, 'Today', 'النهارده'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _TodayTile(
                    icon: Icons.checklist,
                    label: tr(context, 'Checklist left', 'متبقي في القائمة'),
                    value: counts?.checklist,
                    onTap: () => context.go('/checklists'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TodayTile(
                    icon: Icons.task_alt,
                    label: tr(context, 'Open tasks', 'مهام مفتوحة'),
                    value: counts?.tasks,
                    onTap: () => context.go('/tasks'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayTile extends StatelessWidget {
  const _TodayTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final int? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon),
              const SizedBox(height: 8),
              Text(
                value?.toString() ?? '-',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
