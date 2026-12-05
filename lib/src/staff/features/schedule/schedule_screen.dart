import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';

String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

class ScheduleDay {
  ScheduleDay(
    this.date,
    this.kind,
    this.start,
    this.end,
    this.place,
    this.dayOffKind,
    this.shiftType,
  );
  final DateTime date;
  final String kind; // shift | day_off | holiday | none
  final String? start, end, place, dayOffKind, shiftType;
}

/// Key: `from|to` (yyyy-MM-dd), at most 62 days.
final staffScheduleProvider = FutureProvider.autoDispose
    .family<Map<String, ScheduleDay>, String>((ref, key) async {
      final api = ref.watch(staffApiProvider);
      final p = key.split('|');
      final j = await api.get('jarz_pos.api.staff.get_my_schedule', {
        'from_date': p[0],
        'to_date': p[1],
      });
      if (j['ok'] == false) {
        throw StaffApiException(
          '${j['code'] ?? 'OTHER'}',
          '${j['message'] ?? 'Failed'}',
        );
      }
      final out = <String, ScheduleDay>{};
      for (final d in (j['days'] as List? ?? const [])) {
        if (d is! Map) continue;
        final dt = DateTime.tryParse('${d['date']}');
        if (dt == null) continue;
        out['${d['date']}'] = ScheduleDay(
          dt,
          '${d['kind'] ?? 'none'}',
          d['start']?.toString(),
          d['end']?.toString(),
          (d['location_name']?.toString().isNotEmpty ?? false)
              ? d['location_name'].toString()
              : d['branch']?.toString(),
          d['day_off_kind']?.toString(),
          d['shift_type']?.toString(),
        );
      }
      return out;
    });

String _hm(String? t) {
  if (t == null || t.isEmpty) return '';
  final p = t.split(':');
  return p.length >= 2 ? '${p[0].padLeft(2, '0')}:${p[1]}' : t;
}

/// Egypt's week starts on Saturday.
DateTime weekStart(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  final back = (day.weekday - DateTime.saturday) % 7;
  return day.subtract(Duration(days: back));
}

class StaffScheduleScreen extends ConsumerStatefulWidget {
  const StaffScheduleScreen({super.key});
  @override
  ConsumerState<StaffScheduleScreen> createState() => _ScheduleState();
}

class _ScheduleState extends ConsumerState<StaffScheduleScreen> {
  bool _month = false;
  DateTime _anchor = DateTime.now();
  DateTime? _picked;

  DateTime get _from =>
      _month ? DateTime(_anchor.year, _anchor.month, 1) : weekStart(_anchor);
  DateTime get _to => _month
      ? DateTime(_anchor.year, _anchor.month + 1, 0)
      : weekStart(_anchor).add(const Duration(days: 6));

  void _shift(int dir) => setState(() {
    _picked = null;
    _anchor = _month
        ? DateTime(_anchor.year, _anchor.month + dir, 1)
        : _anchor.add(Duration(days: 7 * dir));
  });

  @override
  Widget build(BuildContext context) {
    final loc = isArabic(context) ? 'ar' : 'en';
    final key = '${_ymd(_from)}|${_ymd(_to)}';
    final async = ref.watch(staffScheduleProvider(key));
    final title = _month
        ? DateFormat('MMMM yyyy', loc).format(_anchor)
        : '${DateFormat('d MMM', loc).format(_from)} - ${DateFormat('d MMM', loc).format(_to)}';
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Schedule', 'الجدول'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(tr(context, 'Week', 'أسبوع')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(tr(context, 'Month', 'شهر')),
                ),
              ],
              selected: {_month},
              onSelectionChanged: (s) => setState(() {
                _month = s.first;
                _picked = null;
              }),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => _shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              IconButton(
                onPressed: () => _shift(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  _Err(e, () => ref.invalidate(staffScheduleProvider(key))),
              data: (days) => _month
                  ? SingleChildScrollView(child: _monthView(context, days))
                  : _weekView(context, days),
            ),
          ),
        ],
      ),
    );
  }

  Widget _weekView(BuildContext context, Map<String, ScheduleDay> days) {
    return ListView(
      children: [
        for (var i = 0; i < 7; i++)
          _DayTile(
            date: _from.add(Duration(days: i)),
            day: days[_ymd(_from.add(Duration(days: i)))],
          ),
      ],
    );
  }

  Widget _monthView(BuildContext context, Map<String, ScheduleDay> days) {
    final first = _from;
    final lead = (first.weekday - DateTime.saturday) % 7;
    final count = _to.day;
    final loc = isArabic(context) ? 'ar' : 'en';
    final headers = [
      for (var i = 0; i < 7; i++)
        DateFormat('E', loc).format(DateTime(2026, 12, 5 + i)), // 5 Dec 2026 = Saturday
    ];
    final sel = _picked == null ? null : days[_ymd(_picked!)];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final h in headers)
                Expanded(
                  child: Center(
                    child: Text(
                      h,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < lead; i++) const SizedBox.shrink(),
              for (var d = 1; d <= count; d++)
                _MonthCell(
                  day: d,
                  info: days[_ymd(DateTime(first.year, first.month, d))],
                  selected: _picked != null && _picked!.day == d,
                  onTap: () => setState(
                    () => _picked = DateTime(first.year, first.month, d),
                  ),
                ),
            ],
          ),
        ),
        if (_picked != null) _DayTile(date: _picked!, day: sel),
      ],
    );
  }
}

Color _kindColor(String? kind) => switch (kind) {
  'shift' => Colors.green,
  'day_off' => Colors.orange,
  'holiday' => Colors.blue,
  _ => Colors.grey,
};

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.day,
    required this.info,
    required this.selected,
    required this.onTap,
  });
  final int day;
  final ScheduleDay? info;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final empty = info == null || info!.kind == 'none';
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: _kindColor(info?.kind).withValues(alpha: empty ? 0.05 : 0.18),
          borderRadius: BorderRadius.circular(8),
          border: selected
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                )
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('$day'),
            if (info?.kind == 'shift')
              Text(_hm(info!.start), style: const TextStyle(fontSize: 9)),
          ],
        ),
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.date, required this.day});
  final DateTime date;
  final ScheduleDay? day;
  @override
  Widget build(BuildContext context) {
    final loc = isArabic(context) ? 'ar' : 'en';
    final kind = day?.kind ?? 'none';
    final String text = switch (kind) {
      'shift' =>
        '${_hm(day!.start)} - ${_hm(day!.end)}'
            '${(day!.place ?? '').isNotEmpty ? '  ·  ${day!.place}' : ''}',
      'day_off' =>
        tr(context, 'Day off', 'إجازة') +
            ((day!.dayOffKind ?? '').isNotEmpty ? ' (${day!.dayOffKind})' : ''),
      'holiday' => tr(context, 'Holiday', 'عطلة رسمية'),
      _ => tr(context, 'Nothing scheduled', 'مفيش جدول'),
    };
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: _kindColor(kind).withValues(alpha: 0.2),
        child: Text('${date.day}'),
      ),
      title: Text(DateFormat('EEEE', loc).format(date)),
      subtitle: Text(text),
    );
  }
}

class _Err extends StatelessWidget {
  const _Err(this.error, this.retry);
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) {
    final e = error;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            e is StaffApiException && e.isNetwork
                ? tr(context, 'No connection.', 'مفيش اتصال.')
                : (e is StaffApiException
                      ? e.message
                      : tr(context, 'Could not load.', 'معرفناش نحمّل.')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: retry,
            child: Text(tr(context, 'Retry', 'إعادة المحاولة')),
          ),
        ],
      ),
    );
  }
}
