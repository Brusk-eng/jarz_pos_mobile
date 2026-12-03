import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../leads/state/my_location_notifier.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// A courier's delivery: the order, the cash collected, who received it, and
/// (when the courier chooses) where it was handed over. The position comes
/// from the app's own location helper (the leads map uses the same one).
class DeliveryDraftCard extends ConsumerWidget {
  const DeliveryDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final DeliveryDraft draft;
  final ValueChanged<DeliveryDraft> onChanged;
  final bool enabled;

  Future<void> _attach(BuildContext context, WidgetRef ref) async {
    await ref.read(myLocationProvider.notifier).locate();
    final fix = ref.read(myLocationProvider);
    final position = fix.position;
    if (position == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.assistantDeliveryLocationFailed)),
      );
      return;
    }
    onChanged(
      draft.copyWith(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: fix.accuracyMetres,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final busy = ref.watch(myLocationProvider.select((s) => s.isBusy));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.local_shipping_outlined,
          title: l10n.assistantDeliveryTitle,
        ),
        ListTile(
          key: const ValueKey('dl-invoice'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.assistantOrderLabel),
          subtitle: Text(
            draft.invoiceLabel ?? draft.invoice ?? draft.invoiceText ?? '—',
          ),
        ),
        if (draft.outstanding != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l10n.assistantDeliveryOutstanding(
                assistantFormatMoney(draft.outstanding!),
              ),
              key: const ValueKey('dl-outstanding'),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        AssistantNumberField(
          key: const ValueKey('dl-collected'),
          label: l10n.assistantDeliveryCollected,
          value: draft.collectedAmount,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(collectedAmount: v)),
        ),
        if (draft.amountDiffers)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantDeliveryAmountDiffers,
              key: const ValueKey('dl-differs'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: kAssistantWarnColor,
              ),
            ),
          ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('dl-recipient'),
          label: l10n.assistantDeliveryRecipient,
          value: draft.recipientName,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(recipientName: v)),
        ),
        if (draft.deliveryCodeRequired) ...[
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('dl-code'),
            initialValue: draft.deliveryCode,
            enabled: enabled,
            keyboardType: TextInputType.number,
            onChanged: (v) => onChanged(draft.copyWith(deliveryCode: v)),
            decoration: InputDecoration(
              isDense: true,
              labelText: '${l10n.assistantDeliveryCode} *',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (draft.hasLocation)
          Row(
            children: [
              const Icon(Icons.my_location, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(l10n.assistantDeliveryLocationAttached)),
              TextButton(
                key: const ValueKey('dl-location-clear'),
                onPressed: enabled
                    ? () => onChanged(draft.copyWith(clearLocation: true))
                    : null,
                child: Text(l10n.assistantDeliveryRemoveLocation),
              ),
            ],
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('dl-location'),
              onPressed: enabled && !busy ? () => _attach(context, ref) : null,
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(l10n.assistantDeliveryAttachLocation),
            ),
          ),
      ],
    );
  }
}
