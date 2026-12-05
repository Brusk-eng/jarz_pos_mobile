import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';

final staffAttendanceProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, month) async {
      final api = ref.watch(staffApiProvider);
      final j = await api.get(
        'jarz_pos.api.staff_checkin.get_my_attendance',
        {'month': month},
      );
      if (j['ok'] == false) {
        throw StaffApiException(
          '${j['code'] ?? 'OTHER'}',
          '${j['message'] ?? 'Failed'}',
        );
      }
      return j;
    });

/// Label and colour of each status; an unknown status shows as written.
({String en, String ar, Color color}) statusStyle(String s) {
  switch (s.toLowerCase()) {
    case 'present':
      return (en: 'Present', ar: 'حاضر', color: Colors.green);
    case 'late':
    case 'late_unmatched':
      return (en: 'Late', ar: 'متأخر', color: Colors.orange);
    case 'absent':
      return (en: 'Absent', ar: 'غائب', color: Colors.red);
    case 'off':
    case 'day off':
    case 'day_off':
      return (en: 'Day off', ar: 'إجازة', color: Colors.blueGrey);
    case 'holiday':
      return (en: 'Holiday', ar: 'عطلة', color: Colors.blue);
    case 'pending':
      return (en: 'Pending', ar: 'لسه', color: Colors.grey);
    case 'not_rostered':
      return (en: 'Not on roster', ar: 'مفيش شيفت', color: Colors.grey);
    case 'incomplete':
    case 'missing out':
      return (en: 'Incomplete', ar: 'ناقص انصراف', color: Colors.deepOrange);
    default:
      return (en: s, ar: s, color: Colors.grey);
  }
}

String _hm(String? t) {
  if (t == null || t.isEmpty || t == 'null') return '--:--';
  final dt = DateTime.tryParse(t.replaceFirst(' ', 'T'));
  if (dt != null && t.length > 8) return DateFormat('HH:mm').format(dt);
  final p = t.split(':');
  return p.length >= 2 ? '${p[0].padLeft(2, '0')}:${p[1]}' : t;
}

class StaffAttendanceScreen extends ConsumerStatefulWidget {
  const StaffAttendanceScreen({super.key});
  @override
  ConsumerState<StaffAttendanceScreen> createState() => _AttState();
}

class _AttState extends ConsumerState<StaffAttendanceScreen> {
  DateTime _m = DateTime(DateTime.now().year, DateTime.now().month, 1);

  @override
  Widget build(BuildContext context) {
    final loc = isArabic(context) ? 'ar' : 'en';
    final key = DateFormat('yyyy-MM').format(_m);
    final async = ref.watch(staffAttendanceProvider(key));
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Attendance', 'الحضور'))),
      body: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () =>
                    setState(() => _m = DateTime(_m.year, _m.month - 1, 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                DateFormat('MMMM yyyy', loc).format(_m),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              IconButton(
                onPressed: () =>
                    setState(() => _m = DateTime(_m.year, _m.month + 1, 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e is StaffApiException && e.isNetwork
                          ? tr(context, 'No connection.', 'مفيش اتصال.')
                          : (e is StaffApiException ? e.message : '$e'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          ref.invalidate(staffAttendanceProvider(key)),
                      child: Text(tr(context, 'Retry', 'إعادة المحاولة')),
                    ),
                  ],
                ),
              ),
              data: (j) => _content(context, j, loc),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, Map<String, dynamic> j, String loc) {
    final t = j['totals'] is Map
        ? Map<String, dynamic>.from(j['totals'])
        : <String, dynamic>{};
    final days = (j['days'] as List? ?? const []).whereType<Map>().toList();
    final worked = (t['worked_minutes'] as num?)?.toInt() ?? 0;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              _chip(tr(context, 'Present', 'حضور'), '${t['present'] ?? 0}', Colors.green),
              _chip(tr(context, 'Late', 'تأخير'), '${t['late'] ?? 0}', Colors.orange),
              _chip(tr(context, 'Absent', 'غياب'), '${t['absent'] ?? 0}', Colors.red),
              _chip(tr(context, 'Off', 'إجازة'), '${t['off'] ?? 0}', Colors.blueGrey),
              _chip(tr(context, 'Hours', 'ساعات'), (worked / 60).toStringAsFixed(1), Colors.indigo),
            ],
          ),
        ),
        const Divider(),
        if (days.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                tr(context, 'No records this month.', 'مفيش سجلات الشهر ده.'),
              ),
            ),
          ),
        for (final d in days) _dayRow(context, d, loc),
      ],
    );
  }

  Widget _chip(String label, String v, Color color) => Chip(
    backgroundColor: color.withValues(alpha: 0.12),
    label: Text('$label: $v'),
  );

  Widget _dayRow(BuildContext context, Map d, String loc) {
    final st = statusStyle('${d['status']}');
    final date = DateTime.tryParse('${d['date']}');
    final late = (d['late_minutes'] as num?)?.toInt() ?? 0;
    final inOut = (d['first_in'] != null || d['last_out'] != null)
        ? '${_hm(d['first_in']?.toString())} - ${_hm(d['last_out']?.toString())}'
        : '';
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: st.color.withValues(alpha: 0.18),
        child: Text(
          date == null ? '' : '${date.day}',
          style: const TextStyle(fontSize: 12),
        ),
      ),
      title: Text(
        isArabic(context) ? st.ar : st.en,
        style: TextStyle(color: st.color, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          if (date != null) DateFormat('EEEE', loc).format(date),
          if (inOut.isNotEmpty) inOut,
          if (late > 0)
            '${tr(context, 'late', 'تأخير')} $late ${tr(context, 'min', 'د')}',
        ].join('  ·  '),
      ),
    );
  }
}
