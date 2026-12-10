import 'package:flutter/material.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';

import '../localization/localization_extensions.dart';

String? buildOfdBlockingErrorMessage(Map<String, dynamic> previewResponse) {
  final rawErrors = previewResponse['blocking_errors'];
  if (rawErrors is! List) {
    return null;
  }

  final errors = rawErrors
      .map((entry) => entry?.toString().trim() ?? '')
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
  if (errors.isEmpty) {
    return null;
  }

  return errors.join('\n');
}

/// Wire values of `shortage_cause`, as every dispatch endpoint accepts them.
abstract final class OfdShortageCauses {
  static const receivedNotEntered = 'received_not_entered';
  static const countWrong = 'count_wrong';
  static const other = 'other';

  static const all = [receivedNotEntered, countWrong, other];
}

/// The minimum note length the server accepts for [OfdShortageCauses.other].
const int ofdShortageOtherNoteMinLength = 3;

/// What the operator answered when they said "I have it physically".
class OfdShortageApproval {
  const OfdShortageApproval({required this.cause, this.note = ''});

  /// One of [OfdShortageCauses].
  final String cause;

  /// Free text. Required (3+ chars) for [OfdShortageCauses.other] only.
  final String note;

  /// The `shortage_reason` to send. A server older than the cause field
  /// still refuses an approval without a reason, so a cause picked without a
  /// note is spelled out in words rather than sent empty.
  String get reason {
    final trimmed = note.trim();
    if (trimmed.isNotEmpty) return trimmed;
    switch (cause) {
      case OfdShortageCauses.receivedNotEntered:
        return 'Stock arrived, not entered yet';
      case OfdShortageCauses.countWrong:
        return 'System count is wrong';
      default:
        return cause;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is OfdShortageApproval && other.cause == cause && other.note == note;

  @override
  int get hashCode => Object.hash(cause, note);

  @override
  String toString() => 'OfdShortageApproval(cause: $cause, note: $note)';
}

enum OfdShortageChoice {
  /// "I have it physically": dispatch with [OfdShortageDecision.approval].
  approved,

  /// "I don't have it": nothing is dispatched; the order is edited instead.
  editOrder,

  /// Backed out of the dialog.
  cancelled,
}

class OfdShortageDecision {
  const OfdShortageDecision._(this.choice, this.approval);

  const OfdShortageDecision.approved(OfdShortageApproval approval)
      : this._(OfdShortageChoice.approved, approval);

  static const editOrder = OfdShortageDecision._(OfdShortageChoice.editOrder, null);
  static const cancelled = OfdShortageDecision._(OfdShortageChoice.cancelled, null);

  final OfdShortageChoice choice;
  final OfdShortageApproval? approval;
}

/// The shortage params a dispatch call carries once the preview has been
/// cleared. [none] = the preview found nothing to approve.
class OfdDispatchClearance {
  const OfdDispatchClearance([this.approval]);

  static const none = OfdDispatchClearance();

  final OfdShortageApproval? approval;

  bool get shortageApproved => approval != null;
  String? get shortageReason => approval?.reason;
  String? get shortageCause => approval?.cause;
}

/// Short items from a preview response (`preview.approvable_shortages`).
List<Map<String, dynamic>> ofdShortageEntries(Map<String, dynamic> previewResponse) {
  final preview = previewResponse['preview'];
  final raw = preview is Map
      ? ((preview['approvable_shortages'] ?? preview['shortages']) as List? ?? const [])
      : const [];
  return raw
      .whereType<Map>()
      .map((entry) => Map<String, dynamic>.from(entry))
      .toList(growable: false);
}

/// The invoices named on the short items, when the preview says which order
/// each line belongs to (a trip preview spans several orders).
List<String> ofdShortageInvoices(Map<String, dynamic> previewResponse) {
  final names = <String>{};
  void add(dynamic value) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) names.add(text);
  }

  for (final entry in ofdShortageEntries(previewResponse)) {
    add(entry['woo_order_id'] ?? entry['invoice'] ?? entry['invoice_name'] ?? entry['sales_invoice']);
    // The server's shortage lines carry `invoice_names` (one item can be short
    // across several orders of a trip); `invoices` is accepted too.
    for (final key in const ['invoice_names', 'invoices']) {
      final many = entry[key];
      if (many is List) {
        for (final value in many) {
          add(value is Map ? (value['woo_order_id'] ?? value['invoice'] ?? value['name']) : value);
        }
      }
    }
  }
  return names.toList(growable: false);
}

/// What a single order's Out For Delivery preview asks of the operator, once
/// its blocking errors have been ruled out.
enum OfdPreviewOutcome {
  /// Nothing is short: dispatch goes ahead.
  clear,

  /// The branch is short: ask "I have it physically" / "I don't have it".
  askBranch,

  /// A factory-shipped order is short at the factory store. Nobody at the
  /// branch can vouch for that stock and the server hard-refuses it, so the
  /// branch dialog is never offered: [ofdFactoryShortageMessage] is shown.
  factoryShort,
}

OfdPreviewOutcome ofdPreviewOutcome(
  Map<String, dynamic> previewResponse, {
  required bool fromFactory,
}) {
  if (previewResponse['requires_shortage_reason'] != true) {
    return OfdPreviewOutcome.clear;
  }
  return fromFactory
      ? OfdPreviewOutcome.factoryShort
      : OfdPreviewOutcome.askBranch;
}

/// The refusal shown for [OfdPreviewOutcome.factoryShort]: a heading, then one
/// line per short item with the factory's available and the needed quantity.
String ofdFactoryShortageMessage(
  AppLocalizations l10n,
  Map<String, dynamic> previewResponse,
) {
  final lines = <String>[l10n.ofdFactoryShortageMessage];
  for (final entry in ofdShortageEntries(previewResponse)) {
    lines.add(
      l10n.ofdFactoryShortageItemLine(
        _itemLabel(entry),
        _formatQty(entry['available_qty']),
        _formatQty(entry['required_qty']),
      ),
    );
  }
  return lines.join('\n');
}

/// Asks what to do about a stock shortage at Out For Delivery.
///
/// Two answers: "I have it physically" (pick a cause, managers are alerted,
/// dispatch goes ahead) or "I don't have it" (nothing is dispatched; the
/// caller opens the order for editing). [isTrip] only changes the second
/// button's wording, since a trip has no single order to edit.
Future<OfdShortageDecision> showOfdShortageDialog(
  BuildContext context,
  Map<String, dynamic> previewResponse, {
  bool isTrip = false,
}) async {
  final result = await showDialog<OfdShortageDecision>(
    context: context,
    barrierDismissible: false,
    builder: (_) => OfdShortageDialog(
      shortages: ofdShortageEntries(previewResponse),
      isTrip: isTrip,
    ),
  );
  return result ?? OfdShortageDecision.cancelled;
}

class OfdShortageDialog extends StatefulWidget {
  const OfdShortageDialog({
    super.key,
    required this.shortages,
    this.isTrip = false,
  });

  final List<Map<String, dynamic>> shortages;
  final bool isTrip;

  @override
  State<OfdShortageDialog> createState() => _OfdShortageDialogState();
}

class _OfdShortageDialogState extends State<OfdShortageDialog> {
  final _noteController = TextEditingController();
  bool _pickingCause = false;
  String? _cause;
  String? _error;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _confirm() {
    final l10n = context.l10n;
    final cause = _cause;
    if (cause == null) {
      setState(() => _error = l10n.ofdShortagePickCause);
      return;
    }
    final note = _noteController.text.trim();
    if (cause == OfdShortageCauses.other && note.length < ofdShortageOtherNoteMinLength) {
      setState(() => _error = l10n.ofdShortageNoteTooShort);
      return;
    }
    Navigator.of(context).pop(
      OfdShortageDecision.approved(OfdShortageApproval(cause: cause, note: note)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(l10n.ofdShortageChoiceTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.ofdShortageChoiceMessage),
              if (widget.shortages.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final entry in widget.shortages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      l10n.ofdShortageItemLine(
                        _itemLabel(entry),
                        _formatQty(entry['available_qty']),
                        _formatQty(entry['required_qty']),
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              if (!_pickingCause) ..._buildChoices(context) else ..._buildCauseStep(context),
            ],
          ),
        ),
      ),
      actions: [
        if (_pickingCause) ...[
          TextButton(
            onPressed: () => setState(() {
              _pickingCause = false;
              _error = null;
            }),
            child: Text(l10n.ofdShortageBack),
          ),
          FilledButton(
            key: const Key('ofdShortageSend'),
            onPressed: _confirm,
            child: Text(l10n.ofdShortageSend),
          ),
        ] else
          TextButton(
            onPressed: () => Navigator.of(context).pop(OfdShortageDecision.cancelled),
            child: Text(l10n.commonCancel),
          ),
      ],
    );
  }

  List<Widget> _buildChoices(BuildContext context) {
    final l10n = context.l10n;
    return [
      FilledButton.icon(
        key: const Key('ofdShortageHaveIt'),
        onPressed: () => setState(() {
          _pickingCause = true;
          _error = null;
        }),
        icon: const Icon(Icons.inventory_2_outlined),
        label: Text(l10n.ofdShortageHaveIt),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const Key('ofdShortageEditOrder'),
        onPressed: () => Navigator.of(context).pop(OfdShortageDecision.editOrder),
        icon: Icon(widget.isTrip ? Icons.block : Icons.edit_outlined),
        label: Text(widget.isTrip ? l10n.ofdShortageDontSend : l10n.ofdShortageEditOrder),
      ),
    ];
  }

  List<Widget> _buildCauseStep(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isOther = _cause == OfdShortageCauses.other;
    final labels = {
      OfdShortageCauses.receivedNotEntered: l10n.ofdShortageCauseReceived,
      OfdShortageCauses.countWrong: l10n.ofdShortageCauseCountWrong,
      OfdShortageCauses.other: l10n.ofdShortageCauseOther,
    };

    return [
      Text(l10n.ofdShortageCausePrompt, style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final cause in OfdShortageCauses.all)
        ListTile(
          key: Key('ofdShortageCause_$cause'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            _cause == cause ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: _cause == cause ? theme.colorScheme.primary : null,
          ),
          title: Text(labels[cause]!),
          onTap: () => setState(() {
            _cause = cause;
            _error = null;
          }),
        ),
      const SizedBox(height: 4),
      TextField(
        key: const Key('ofdShortageNote'),
        controller: _noteController,
        minLines: 1,
        maxLines: 3,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: l10n.ofdShortageNoteLabel,
          hintText: isOther ? l10n.ofdShortageNoteRequiredHint : l10n.ofdShortageNoteOptionalHint,
          border: const OutlineInputBorder(),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 6),
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
      ],
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.notifications_active_outlined, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(l10n.ofdShortageManagersNotified, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    ];
  }
}

String _itemLabel(Map<String, dynamic> entry) {
  final itemName = (entry['item_name'] ?? '').toString().trim();
  final itemCode = (entry['item_code'] ?? '').toString().trim();
  return itemName.isNotEmpty ? itemName : itemCode;
}

String _formatQty(dynamic value) {
  final qty = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;
  return qty == qty.roundToDouble()
      ? qty.toInt().toString()
      : qty.toStringAsFixed(2);
}
