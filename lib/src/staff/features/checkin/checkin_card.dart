import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import 'checkin_confirm_sheet.dart';
import 'checkin_models.dart';
import 'checkin_providers.dart';

/// The big card on Home: today's shift, last punch, Check in / Check out.
class StaffCheckinCard extends ConsumerWidget {
  const StaffCheckinCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(staffCheckinStateProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: async.when(
          loading: () => const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => _error(context, ref, e),
          data: (s) => _CardBody(state: s),
        ),
      ),
    );
  }

  Widget _error(BuildContext context, WidgetRef ref, Object e) {
    final net = e is StaffApiException && e.isNetwork;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          net
              ? tr(context, 'No connection.', 'مفيش اتصال.')
              : (e is StaffApiException
                    ? e.message
                    : tr(context, 'Could not load.', 'معرفناش نحمّل.')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => ref.invalidate(staffCheckinStateProvider),
          child: Text(tr(context, 'Retry', 'إعادة المحاولة')),
        ),
      ],
    );
  }
}

class _CardBody extends ConsumerWidget {
  const _CardBody({required this.state});
  final CheckinState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sh = state.shift;
    final last = state.last;
    final ar = isArabic(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(context, "Today's shift", 'شيفت النهارده'), style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        if (sh == null)
          Text(
            tr(context, 'No shift today.', 'مفيش شيفت النهارده.'),
            style: theme.textTheme.titleMedium,
          )
        else ...[
          Text(
            '${_hm(sh.start)} - ${_hm(sh.end)}',
            style: theme.textTheme.headlineSmall,
          ),
          if (sh.placeName.isNotEmpty)
            Text(sh.placeName, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: 14),
        if (!state.enabled)
          Text(
            tr(context, 'Check-in from the phone is turned off.',
                'التسجيل من الموبايل مقفول حاليًا.'),
          )
        else
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              key: const Key('staff_checkin_button'),
              style: FilledButton.styleFrom(
                backgroundColor: state.isIn ? null : Colors.orange.shade800,
              ),
              onPressed: () async {
                final ok = await showCheckinSheet(context, state);
                if (ok) ref.invalidate(staffCheckinStateProvider);
              },
              icon: Icon(state.isIn ? Icons.login : Icons.logout),
              label: Text(
                state.isIn
                    ? tr(context, 'Check in', 'تسجيل حضور')
                    : tr(context, 'Check out', 'تسجيل انصراف'),
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ),
        if (last != null && last.time != null) ...[
          const SizedBox(height: 10),
          Text(
            '${last.logType == 'IN' ? tr(context, 'Last: check-in', 'آخر تسجيل: حضور') : tr(context, 'Last: check-out', 'آخر تسجيل: انصراف')}'
            ' ${DateFormat('d MMM HH:mm', ar ? 'ar' : 'en').format(last.time!)}'
            '${last.remote ? ' (${tr(context, 'remote', 'من برّه')})' : ''}',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

String _hm(String? t) {
  if (t == null || t.isEmpty) return '--:--';
  final parts = t.split(':');
  return parts.length >= 2 ? '${parts[0].padLeft(2, '0')}:${parts[1]}' : t;
}
