import 'package:flutter/material.dart';

import '../../data/repositories/pos_repository.dart';

// Inline bilingual strings, not .arb keys: an .arb edit forces a full APK.
String _bi(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

String _amount(double? value) {
  if (value == null) return '?';
  return value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
}

/// Asks whether an order edit that cuts the total by more than half is right.
/// Lists what the order will hold, because the check exists to catch an edit
/// that lost items. Dismissing it means no.
Future<bool> confirmLargeReductionDialog(
  BuildContext context, {
  required AmendmentRejectedException refusal,
  required List<Map<String, dynamic>> cartItems,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('large-reduction-dialog'),
      title: Text(
        _bi(
          dialogContext,
          'This cuts the order by more than half',
          'التعديل ده بيقلل الأوردر لأقل من النص',
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _bi(
                dialogContext,
                'Order now: ${_amount(refusal.sourceGrandTotal)} EGP\n'
                    'After the edit: ${_amount(refusal.submittedTotal)} EGP, '
                    'before delivery',
                'الأوردر دلوقتي: ${_amount(refusal.sourceGrandTotal)} جنيه\n'
                    'بعد التعديل: ${_amount(refusal.submittedTotal)} جنيه '
                    'قبل التوصيل',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _bi(dialogContext, 'The order will be:', 'الأوردر هيبقى:'),
              style: Theme.of(dialogContext).textTheme.titleSmall,
            ),
            for (final item in cartItems)
              Text(
                '${item['quantity']} × ${item['item_name'] ?? item['item_code']}',
              ),
            const SizedBox(height: 12),
            Text(_bi(dialogContext, 'Are you sure?', 'متأكد؟')),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(_bi(dialogContext, 'Back to the order', 'رجوع للأوردر')),
        ),
        FilledButton(
          key: const ValueKey('large-reduction-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(_bi(dialogContext, 'Yes, save it', 'أيوه، احفظ')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
