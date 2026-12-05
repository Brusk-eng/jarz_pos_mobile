import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/staff_strings.dart';
import '../../core/session/staff_session.dart';

class StaffNotLinkedScreen extends ConsumerWidget {
  const StaffNotLinkedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.link_off, size: 64),
                const SizedBox(height: 16),
                Text(
                  tr(
                    context,
                    'Your account is not linked to an employee.',
                    'حسابك مش مربوط بموظف.',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    context,
                    'Ask your manager to link your user to your employee record.',
                    'اطلب من المدير يربط حسابك بملف الموظف بتاعك.',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () => ref.invalidate(staffBootstrapProvider),
                  child: Text(tr(context, 'Check again', 'اتأكد تاني')),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(staffAuthProvider.notifier).logout(),
                  child: Text(tr(context, 'Log out', 'تسجيل الخروج')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
