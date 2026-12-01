import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/stock_handover_models.dart';
import '../../data/stock_transfer_service.dart';
import 'handover_format.dart';

// Strings are inline (not `.arb`) on purpose: a new `.arb` key forces a full
// APK release instead of a Shorebird patch. Same pattern as the attendance
// device flags.
bool _isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// The small text action on a changed handover card.
String handoverSeeChangesLabel(BuildContext context) =>
    _isArabic(context) ? 'عرض التعديلات' : 'See changes';

/// Opens the before/after history of [name] in a bottom sheet.
Future<void> showHandoverHistorySheet(
  BuildContext context, {
  required String name,
  String? posProfile,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => HandoverHistorySheet(name: name, posProfile: posProfile),
  );
}

/// Loads the history (loading / error with retry) and shows it.
class HandoverHistorySheet extends ConsumerStatefulWidget {
  const HandoverHistorySheet({
    super.key,
    required this.name,
    this.posProfile,
  });

  final String name;
  final String? posProfile;

  @override
  ConsumerState<HandoverHistorySheet> createState() =>
      _HandoverHistorySheetState();
}

class _HandoverHistorySheetState extends ConsumerState<HandoverHistorySheet> {
  late Future<HandoverHistory> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<HandoverHistory> _load() => ref
      .read(stockTransferServiceProvider)
      .getHandoverHistory(widget.name, posProfile: widget.posProfile);

  void _retry() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    final ar = _isArabic(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: FutureBuilder<HandoverHistory>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snap.hasError || snap.data == null) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ar
                        ? 'تعذّر تحميل التعديلات'
                        : 'Could not load the changes',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh),
                    label: Text(ar ? 'إعادة المحاولة' : 'Retry'),
                  ),
                ],
              ),
            );
          }
          return HandoverHistoryContent(history: snap.data!);
        },
      ),
    );
  }
}

/// The history itself, from an already-parsed model (testable without network).
class HandoverHistoryContent extends StatelessWidget {
  const HandoverHistoryContent({super.key, required this.history});

  final HandoverHistory history;

  String _who(String by, String? side) {
    if (by.isEmpty) return side ?? '';
    return (side == null || side.isEmpty) ? by : '$by ($side)';
  }

  String _eventTitle(BuildContext context, HandoverHistoryEvent e) {
    final ar = _isArabic(context);
    final verb = switch (e.type) {
      'changed' => ar ? 'عدّل' : 'Changed by',
      'corrected' => ar ? 'صحّح' : 'Corrected by',
      'confirmed' => ar ? 'أكّد' : 'Confirmed by',
      'rejected' => ar ? 'رفض' : 'Rejected by',
      'cancelled' => ar ? 'ألغى' : 'Cancelled by',
      _ => ar ? 'تحديث بواسطة' : 'Updated by',
    };
    return _join(context, '$verb ${_who(e.byName, e.sideLabel)}'.trim(), e.at);
  }

  String _join(BuildContext context, String head, DateTime? at) {
    final time = handoverTime(context, at);
    return time.isEmpty ? head : '$head · $time';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ar = _isArabic(context);
    final d = history.declared;
    final declaredHead = '${ar ? 'أعلن' : 'Declared by'} '
        '${_who(d.byName, d.sideLabel)}'.trim();

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          handoverLtr(history.name),
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          _join(context, declaredHead, d.at),
          style: theme.textTheme.bodyMedium,
        ),
        if (!history.complete)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              ar
                  ? 'الخطوات السابقة لم تُسجَّل، المتاح هو البداية والنهاية فقط.'
                  : 'Earlier steps were not recorded, only the start and the end.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        const SizedBox(height: 12),
        for (final e in history.events) _EventBlock(
          title: _eventTitle(context, e),
          event: e,
        ),
        const Divider(height: 24),
        Text(
          ar ? 'المُعلَن مقابل المستلَم' : 'Declared vs received',
          style: theme.textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        _FinalHeader(ar: ar),
        for (final r in history.finalRows) _FinalRow(row: r),
      ],
    );
  }
}

String _qtyOrDash(double? v) => v == null ? '—' : handoverQty(v);

class _EventBlock extends StatelessWidget {
  const _EventBlock({required this.title, required this.event});

  final String title;
  final HandoverHistoryEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ar = _isArabic(context);
    final reason = event.reason;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (event.type == 'rejected' && reason != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${ar ? 'السبب' : 'Reason'}: $reason',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ),
          for (final l in event.lines) _EventLine(line: l),
        ],
      ),
    );
  }
}

class _EventLine extends StatelessWidget {
  const _EventLine({required this.line});

  final HandoverHistoryLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ar = _isArabic(context);
    final tag = line.isAdded
        ? (ar ? 'مضاف' : 'added')
        : line.isRemoved
            ? (ar ? 'محذوف' : 'removed')
            : null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line.itemName,
              style: theme.textTheme.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            handoverLtr(
              '${_qtyOrDash(line.before)} → ${_qtyOrDash(line.after)}',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.tertiary,
            ),
          ),
          if (tag != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: theme.colorScheme.tertiary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                tag,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.tertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FinalHeader extends StatelessWidget {
  const _FinalHeader({required this.ar});

  final bool ar;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: Theme.of(context).colorScheme.outline);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(ar ? 'الصنف' : 'Item', style: style)),
          SizedBox(
            width: 72,
            child: Text(ar ? 'المُعلَن' : 'Declared',
                textAlign: TextAlign.end, style: style),
          ),
          SizedBox(
            width: 72,
            child: Text(ar ? 'المستلَم' : 'Received',
                textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

class _FinalRow extends StatelessWidget {
  const _FinalRow({required this.row});

  final HandoverHistoryFinalRow row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final changed = row.isChanged;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              row.itemName,
              style: theme.textTheme.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              _qtyOrDash(row.declared),
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              _qtyOrDash(row.finalQty),
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: changed ? theme.colorScheme.tertiary : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
