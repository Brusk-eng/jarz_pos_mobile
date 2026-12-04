import 'package:flutter/material.dart';

import '../../data/stock_handover_models.dart';

/// Inline EN/AR strings (kept out of the `.arb` files: an `.arb` edit forces a
/// full APK instead of a Shorebird patch).
class PossibleDuplicateStrings {
  PossibleDuplicateStrings.of(BuildContext context)
    : _ar = Localizations.localeOf(context).languageCode == 'ar';

  const PossibleDuplicateStrings.forLanguage(String languageCode)
    : _ar = languageCode == 'ar';

  final bool _ar;

  String get title => _ar ? 'ممكن يكون اتنقل قبل كده' : 'This may already have been moved';
  String get cancel => _ar ? 'إلغاء' : 'Cancel';
  String get sendAnyway => _ar ? 'إرسال على أي حال' : 'Send anyway';
  String get confirmAnyway => _ar ? 'تأكيد على أي حال' : 'Confirm anyway';
  String get pending => _ar ? 'معلّق' : 'Pending';
  String get posted => _ar ? 'متسجل بالفعل' : 'Already posted';
  String get intro => _ar
      ? 'الأصناف دي ليها حركة قريبة:'
      : 'These items have a recent move:';
  String by(String who) => _ar ? 'بواسطة $who' : 'by $who';
}

/// Warns that the stock may already have been moved and asks whether to go on.
/// Resolves true only for the explicit "anyway" button.
Future<bool> showPossibleDuplicateDialog(
  BuildContext context, {
  required List<PossibleDuplicate> duplicates,
  required bool confirming,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => PossibleDuplicateDialog(
      duplicates: duplicates,
      confirming: confirming,
    ),
  );
  return ok == true;
}

class PossibleDuplicateDialog extends StatelessWidget {
  const PossibleDuplicateDialog({
    super.key,
    required this.duplicates,
    this.confirming = false,
  });

  final List<PossibleDuplicate> duplicates;

  /// True for a handover Confirm ("Confirm anyway"), false for a send.
  final bool confirming;

  static String _qty(double q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toString();

  static String _when(PossibleDuplicate d) {
    final raw = d.createdAt ?? d.postingDate ?? '';
    final t = raw.replaceFirst('T', ' ');
    return t.length > 16 ? t.substring(0, 16) : t;
  }

  @override
  Widget build(BuildContext context) {
    final s = PossibleDuplicateStrings.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(s.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.intro),
              for (final d in duplicates) ...[
                const SizedBox(height: 12),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(d.reference, style: theme.textTheme.titleSmall),
                ),
                Text(
                  [
                    d.isPending ? s.pending : s.posted,
                    if (d.who.isNotEmpty) s.by(d.who),
                    if (_when(d).isNotEmpty) _when(d),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                for (final it in d.items)
                  Text('• ${it.label}  x ${_qty(it.qty)}'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirming ? s.confirmAnyway : s.sendAnyway),
        ),
      ],
    );
  }
}
