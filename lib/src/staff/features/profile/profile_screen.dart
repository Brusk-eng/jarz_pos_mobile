import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/staff_strings.dart';
import '../../core/session/staff_session.dart';
import '../../core/version/staff_version.dart';

final staffVersionProvider = FutureProvider<String>(
  (ref) => staffVersionLabel(),
);

class StaffProfileScreen extends ConsumerWidget {
  const StaffProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boot = ref.watch(staffBootstrapProvider).valueOrNull;
    final locale = ref.watch(staffLocaleProvider);
    final version = ref.watch(staffVersionProvider).valueOrNull ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Profile', 'حسابي'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(boot?.displayName ?? ''),
            subtitle: Text(
              [
                '${boot?['user'] ?? ''}',
                if ('${boot?['branch'] ?? ''}'.isNotEmpty) '${boot?['branch']}',
              ].where((e) => e.isNotEmpty).join('  ·  '),
            ),
          ),
          const Divider(),
          Text(
            tr(context, 'Language', 'اللغة'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ar', label: Text('العربية')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {locale.languageCode},
            onSelectionChanged: (s) =>
                ref.read(staffLocaleProvider.notifier).set(Locale(s.first)),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(tr(c, 'Log out?', 'تسجيل الخروج؟')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: Text(tr(c, 'Cancel', 'إلغاء')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(tr(c, 'Log out', 'خروج')),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await ref.read(staffAuthProvider.notifier).logout();
              }
            },
            icon: const Icon(Icons.logout),
            label: Text(tr(context, 'Log out', 'تسجيل الخروج')),
          ),
          const SizedBox(height: 24),
          Center(
            child: Text(
              '${tr(context, 'Version', 'الإصدار')} $version',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
