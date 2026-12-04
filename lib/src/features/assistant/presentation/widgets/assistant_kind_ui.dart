import 'package:flutter/material.dart';

import '../../../../../l10n/app_localizations.dart';
import '../../data/assistant_models.dart';

/// The label of a draft / answer kind (the existing chip labels).
String assistantKindLabel(AppLocalizations l10n, String kind) {
  switch (kind) {
    case AssistantKind.purchaseInvoice:
      return l10n.assistantKindPurchase;
    case AssistantKind.expense:
      return l10n.assistantKindExpense;
    case AssistantKind.production:
      return l10n.assistantKindProduction;
    case AssistantKind.inventoryCount:
      return l10n.assistantKindCount;
    case AssistantKind.purchaseRequest:
      return l10n.assistantKindRequest;
    case AssistantKind.supplierPayment:
      return l10n.assistantKindPaySupplier;
    case AssistantKind.stockTransfer:
      return l10n.assistantKindSendStock;
    case AssistantKind.stockQuestion:
      return l10n.assistantKindAsk;
    case AssistantKind.monthlyPayment:
      return l10n.assistantKindMonthlyPay;
    case AssistantKind.journeyNote:
      return l10n.assistantKindJourneyNote;
    case AssistantKind.newLead:
      return l10n.assistantKindNewLead;
    case AssistantKind.task:
      return l10n.assistantKindTask;
    case AssistantKind.taskUpdate:
      return l10n.assistantKindTaskUpdate;
    case AssistantKind.orderNote:
      return l10n.assistantKindOrderNote;
    case AssistantKind.labelOrder:
      return l10n.assistantKindLabelOrder;
    case AssistantKind.rosterChange:
      return l10n.assistantKindRoster;
    case AssistantKind.businessQuestion:
      return l10n.assistantKindBusiness;
    case AssistantKind.ask:
      return l10n.assistantKindAskAnything;
    case AssistantKind.approval:
      return l10n.assistantKindApproval;
    case AssistantKind.undo:
      return l10n.assistantKindUndo;
    case AssistantKind.delivery:
      return l10n.assistantKindDelivery;
    case AssistantKind.salesOrder:
      return l10n.assistantKindSalesOrder;
    case AssistantKind.cashTransfer:
      return l10n.assistantKindCashTransfer;
    default:
      return kind;
  }
}

IconData assistantKindIcon(String kind) {
  switch (kind) {
    case AssistantKind.purchaseInvoice:
      return Icons.receipt_long_outlined;
    case AssistantKind.expense:
      return Icons.payments_outlined;
    case AssistantKind.production:
      return Icons.blender_outlined;
    case AssistantKind.inventoryCount:
      return Icons.fact_check_outlined;
    case AssistantKind.purchaseRequest:
      return Icons.shopping_cart_outlined;
    case AssistantKind.supplierPayment:
      return Icons.local_shipping_outlined;
    case AssistantKind.stockTransfer:
      return Icons.swap_horiz;
    case AssistantKind.stockQuestion:
      return Icons.inventory_2_outlined;
    case AssistantKind.monthlyPayment:
      return Icons.home_work_outlined;
    case AssistantKind.journeyNote:
      return Icons.edit_note;
    case AssistantKind.newLead:
      return Icons.person_add_alt_outlined;
    case AssistantKind.task:
      return Icons.task_alt;
    case AssistantKind.taskUpdate:
      return Icons.update;
    case AssistantKind.orderNote:
      return Icons.sticky_note_2_outlined;
    case AssistantKind.labelOrder:
      return Icons.label_outline;
    case AssistantKind.rosterChange:
      return Icons.calendar_month_outlined;
    case AssistantKind.businessQuestion:
      return Icons.insights_outlined;
    case AssistantKind.ask:
      return Icons.help_outline;
    case AssistantKind.approval:
      return Icons.approval;
    case AssistantKind.undo:
      return Icons.undo;
    case AssistantKind.delivery:
      return Icons.delivery_dining_outlined;
    case AssistantKind.salesOrder:
      return Icons.phone_in_talk_outlined;
    case AssistantKind.cashTransfer:
      return Icons.account_balance_wallet_outlined;
    default:
      return Icons.auto_awesome;
  }
}

/// A titled group of kinds in the mode sheet.
class AssistantKindGroup {
  const AssistantKindGroup(this.id, this.kinds);

  /// `money`, `stock`, `sales`, `team`, `questions`, `fix`, `other`.
  final String id;
  final List<String> kinds;

  String title(AppLocalizations l10n) => switch (id) {
    'money' => l10n.assistantGroupMoney,
    'stock' => l10n.assistantGroupStock,
    'sales' => l10n.assistantGroupSales,
    'team' => l10n.assistantGroupTeam,
    'questions' => l10n.assistantGroupQuestions,
    'fix' => l10n.assistantGroupFix,
    _ => l10n.assistantGroupOther,
  };
}

const _groupOrder = <(String, List<String>)>[
  (
    'money',
    [
      AssistantKind.purchaseInvoice,
      AssistantKind.supplierPayment,
      AssistantKind.expense,
      AssistantKind.monthlyPayment,
      AssistantKind.cashTransfer,
      AssistantKind.approval,
    ],
  ),
  (
    'stock',
    [
      AssistantKind.production,
      AssistantKind.inventoryCount,
      AssistantKind.purchaseRequest,
      AssistantKind.stockTransfer,
      AssistantKind.labelOrder,
      AssistantKind.delivery,
    ],
  ),
  (
    'sales',
    [
      AssistantKind.salesOrder,
      AssistantKind.orderNote,
      AssistantKind.newLead,
      AssistantKind.journeyNote,
    ],
  ),
  (
    'team',
    [AssistantKind.task, AssistantKind.taskUpdate, AssistantKind.rosterChange],
  ),
  (
    'questions',
    [
      AssistantKind.ask,
      AssistantKind.stockQuestion,
      AssistantKind.businessQuestion,
    ],
  ),
  ('fix', [AssistantKind.undo]),
];

/// The allowed kinds split into the sheet's groups; empty groups are left out
/// and kinds this app does not know yet land in "Other".
List<AssistantKindGroup> groupAssistantKinds(List<String> allowed) {
  final known = <String>{for (final g in _groupOrder) ...g.$2};
  final groups = <AssistantKindGroup>[
    for (final g in _groupOrder)
      AssistantKindGroup(g.$1, [
        for (final k in g.$2)
          if (allowed.contains(k)) k,
      ]),
  ];
  final other = [
    for (final k in allowed)
      if (!known.contains(k) && k != AssistantKind.unsupported) k,
  ];
  if (other.isNotEmpty) groups.add(AssistantKindGroup('other', other));
  return groups.where((g) => g.kinds.isNotEmpty).toList();
}

/// What the mode sheet returned.
sealed class AssistantModeChoice {
  const AssistantModeChoice();
}

class AssistantModeAuto extends AssistantModeChoice {
  const AssistantModeAuto();
}

class AssistantModeBriefing extends AssistantModeChoice {
  const AssistantModeBriefing();
}

class AssistantModeKind extends AssistantModeChoice {
  const AssistantModeKind(this.kind);
  final String kind;
}

/// The "what do you want to do" sheet: Auto, Briefing, then grouped kinds.
Future<AssistantModeChoice?> showAssistantModeSheet(
  BuildContext context, {
  required List<String> allowedKinds,
  required String? selectedKind,
  required bool briefingEnabled,
}) {
  return showModalBottomSheet<AssistantModeChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => _ModeSheet(
      allowedKinds: allowedKinds,
      selectedKind: selectedKind,
      briefingEnabled: briefingEnabled,
    ),
  );
}

class _ModeSheet extends StatelessWidget {
  const _ModeSheet({
    required this.allowedKinds,
    required this.selectedKind,
    required this.briefingEnabled,
  });

  final List<String> allowedKinds;
  final String? selectedKind;
  final bool briefingEnabled;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget tile({
      Key? key,
      required IconData icon,
      required String label,
      required bool selected,
      required AssistantModeChoice choice,
      bool enabled = true,
    }) => ListTile(
      key: key,
      dense: true,
      enabled: enabled,
      leading: Icon(icon, color: selected ? theme.colorScheme.primary : null),
      title: Text(label),
      trailing: selected
          ? Icon(Icons.check, color: theme.colorScheme.primary)
          : null,
      selected: selected,
      onTap: () => Navigator.of(context).pop(choice),
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 4),
            child: Text(
              l10n.assistantModeSheetTitle,
              style: theme.textTheme.titleMedium,
            ),
          ),
          tile(
            key: const ValueKey('mode-auto'),
            icon: Icons.auto_awesome,
            label: l10n.assistantKindAuto,
            selected: selectedKind == null,
            choice: const AssistantModeAuto(),
          ),
          tile(
            key: const ValueKey('mode-briefing'),
            icon: Icons.wb_sunny_outlined,
            label: l10n.assistantBriefingChip,
            selected: false,
            choice: const AssistantModeBriefing(),
            enabled: briefingEnabled,
          ),
          for (final group in groupAssistantKinds(allowedKinds)) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 2),
              child: Text(
                group.title(l10n),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            for (final kind in group.kinds)
              tile(
                key: ValueKey('mode-$kind'),
                icon: assistantKindIcon(kind),
                label: assistantKindLabel(l10n, kind),
                selected: selectedKind == kind,
                choice: AssistantModeKind(kind),
              ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
