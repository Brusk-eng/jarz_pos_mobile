import 'package:flutter/material.dart';
import '../../stock_transfer/presentation/widgets/possible_duplicate_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_routes.dart';
import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/user_error_message.dart';
import '../../../core/network/user_service.dart';
import '../../../core/widgets/app_drawer.dart';
import '../data/models/branch_replenishment.dart';
import '../domain/carton_packing.dart';
import '../domain/replenishment_draft.dart';
import '../state/replenishment_providers.dart';
import 'replenishment_screen.dart';
import 'send_history_page.dart';
import 'widgets/packing_guide_sheet.dart';
import 'widgets/replenishment_format.dart';

/// All branches at once: rows are items, columns are branches, plus a sticky
/// "Factory left" column.
///
/// The factory pool is finite, so the cells are linked (see
/// `domain/linked_allocation.dart`): a jar added to one branch comes from
/// Factory left, or failing that from the other branch that can best spare it.
/// Branches are ticked in their header and the Send action goes to the ticked
/// ones only, one `submit_transfer` per branch exactly as the per-branch view
/// does. Tapping a header opens that per-branch view (packing guide, cartons,
/// branch moves, reset banner).
class ReplenishmentMatrixScreen extends ConsumerWidget {
  const ReplenishmentMatrixScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final roles = ref.watch(userRolesFutureProvider);
    final canPlanProduction = ref.watch(canAccessProductionBoardProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.replenishmentTitle),
        actions: [
          if (canPlanProduction)
            IconButton(
              tooltip: l10n.productionRoundOpenFromSend,
              icon: const Icon(Icons.event_repeat),
              onPressed: () => context.go(AppRoutes.productionRound),
            ),
          IconButton(
            tooltip: ar ? 'المرسل للفروع' : 'Sent to branches',
            icon: const Icon(Icons.history),
            onPressed: () => showSendHistory(
              context,
              ref
                      .read(replenishmentPlanProvider)
                      .valueOrNull
                      ?.source
                      .warehouse ??
                  '',
            ),
          ),
          IconButton(
            tooltip: l10n.replenishmentRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: () =>
                ref.read(replenishmentDraftProvider.notifier).refreshPlan(),
          ),
        ],
      ),
      drawer: const AppDrawer(),
      body: roles.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            ReplenishmentMessage(text: l10n.replenishmentNotAllowed),
        data: (data) => data.canAccessStockTransfer
            ? const _MatrixBody()
            : ReplenishmentMessage(text: l10n.replenishmentNotAllowed),
      ),
    );
  }
}

class _MatrixBody extends ConsumerWidget {
  const _MatrixBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final planAsync = ref.watch(replenishmentPlanProvider);
    final plan = planAsync.valueOrNull;

    if (plan == null && planAsync.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (plan == null) {
      return ReplenishmentMessage(
        text: l10n.replenishmentLoadFailed,
        detail: context.userErrorMessage(planAsync.error),
        onRetry: () =>
            ref.read(replenishmentDraftProvider.notifier).refreshPlan(),
        retryLabel: l10n.commonRetry,
      );
    }
    return Column(
      children: [
        if (planAsync.isLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: plan.hasBranches
              ? _MatrixView(plan: plan)
              : ReplenishmentMessage(
                  text: l10n.replenishmentEmptyTitle,
                  detail: (plan.notice ?? '').trim().isNotEmpty
                      ? plan.notice!.trim()
                      : l10n.replenishmentEmptyNoBranches,
                ),
        ),
      ],
    );
  }
}

/// One item across every branch that carries it.
class _MatrixItem {
  _MatrixItem(this.code);

  final String code;
  final Map<String, ReplenishmentItem> byWarehouse = {};

  ReplenishmentItem get first => byWarehouse.values.first;
  String get name => first.displayName;
  bool get isSmall =>
      byWarehouse.values.any((i) => i.jarSize.toLowerCase() == 'small');
  bool get anySendNow => byWarehouse.values.any((i) => i.sendNow > 0);
}

List<_MatrixItem> _collectItems(ReplenishmentPlan plan) {
  final map = <String, _MatrixItem>{};
  for (final branch in plan.branches) {
    for (final item in branch.items) {
      map
              .putIfAbsent(item.itemCode, () => _MatrixItem(item.itemCode))
              .byWarehouse[branch.warehouse] =
          item;
    }
  }
  return map.values.toList();
}

const double _nameW = 108;
const double _factoryW = 58;
const double _rowH = 70;
const double _groupH = 40;
const double _headH = 96;

class _MatrixView extends ConsumerStatefulWidget {
  const _MatrixView({required this.plan});

  final ReplenishmentPlan plan;

  @override
  ConsumerState<_MatrixView> createState() => _MatrixViewState();
}

class _MatrixViewState extends ConsumerState<_MatrixView> {
  final _headScroll = ScrollController();
  final _bodyScroll = ScrollController();
  bool _showIdle = false;
  bool _showSmall = false;

  @override
  void initState() {
    super.initState();
    _headScroll.addListener(() => _sync(_headScroll, _bodyScroll));
    _bodyScroll.addListener(() => _sync(_bodyScroll, _headScroll));
  }

  void _sync(ScrollController from, ScrollController to) {
    if (!from.hasClients || !to.hasClients) return;
    if ((to.offset - from.offset).abs() > 0.5) to.jumpTo(from.offset);
  }

  @override
  void dispose() {
    _headScroll.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  void _openBranch(ReplenishmentBranch branch) {
    ref.read(selectedBranchWarehouseProvider.notifier).state = branch.warehouse;
    ref.read(replenishmentDraftProvider.notifier).clearResult();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ReplenishmentBranchScreen(embedded: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final draft = ref.watch(replenishmentDraftProvider);
    final selected = ref.watch(selectedSendWarehousesProvider);
    // Keeps the picked-branch provider alive until the detail page reads it.
    ref.watch(selectedBranchWarehouseProvider);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final l10n = context.l10n;
    final theme = Theme.of(context);

    final items = _collectItems(plan);
    final toSend = [
      for (final i in items)
        if (!i.isSmall && i.anySendNow) i,
    ];
    final idle = [
      for (final i in items)
        if (!i.isSmall && !i.anySendNow) i,
    ];
    final small = [
      for (final i in items)
        if (i.isSmall) i,
    ];

    double typed(_MatrixItem item) => item.byWarehouse.entries.fold(
      0.0,
      (s, e) => s + draft.qtyFor(e.key, e.value),
    );
    final smallTyped = small.fold<double>(0, (s, i) => s + typed(i));
    final editedAll = plan.branches.fold<int>(
      0,
      (s, b) => s + draft.editedCount(b),
    );

    final entries = <_Entry>[
      _Entry.group(
        l10n.replenishmentGroupToSend(toSend.length),
        Icons.local_shipping_outlined,
      ),
      for (final i in toSend) _Entry.item(i),
      if (idle.isNotEmpty)
        _Entry.group(
          l10n.replenishmentGroupNothing(idle.length),
          Icons.inventory_2_outlined,
          expanded: _showIdle,
          onTap: () => setState(() => _showIdle = !_showIdle),
        ),
      if (_showIdle)
        for (final i in idle) _Entry.item(i),
      if (small.isNotEmpty)
        _Entry.group(
          smallTyped > 0
              ? '${l10n.replenishmentGroupSmall(small.length)} · ${l10n.replenishmentGroupSmallSending(trimQty(smallTyped))}'
              : l10n.replenishmentGroupSmall(small.length),
          Icons.visibility_off_outlined,
          warn: smallTyped > 0,
          expanded: _showSmall,
          onTap: () => setState(() => _showSmall = !_showSmall),
        ),
      if (_showSmall)
        for (final i in small) _Entry.item(i),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final n = plan.branches.length;
        final free = box.maxWidth - _nameW - _factoryW;
        final colW = (free / n).clamp(118.0, 220.0);
        final allTicked = plan.branches.every(
          (b) => selected.contains(b.warehouse),
        );
        final someTicked = selected.isNotEmpty;

        Widget headerRow() => SizedBox(
          height: _headH,
          child: Row(
            children: [
              SizedBox(
                width: _nameW,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      Checkbox(
                        tristate: true,
                        visualDensity: VisualDensity.compact,
                        value: allTicked ? true : (someTicked ? null : false),
                        onChanged: draft.sending
                            ? null
                            : (_) =>
                                  ref
                                      .read(
                                        selectedSendWarehousesProvider.notifier,
                                      )
                                      .state = allTicked
                                  ? <String>{}
                                  : {
                                      for (final b in plan.branches)
                                        b.warehouse,
                                    },
                      ),
                      Expanded(
                        child: Text(
                          ar ? 'الكل' : 'All',
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: _factoryW,
                child: Text(
                  ar ? 'متبقي بالمصنع' : 'Factory left',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _headScroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final b in plan.branches)
                        SizedBox(
                          width: colW,
                          child: _BranchHeader(
                            branch: b,
                            ticked: selected.contains(b.warehouse),
                            onTick: (v) {
                              final next = {...selected};
                              v
                                  ? next.add(b.warehouse)
                                  : next.remove(b.warehouse);
                              ref
                                      .read(
                                        selectedSendWarehousesProvider.notifier,
                                      )
                                      .state =
                                  next;
                            },
                            onOpen: () => _openBranch(b),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

        Widget leftCell(_Entry e) {
          if (e.item == null) {
            return _GroupLabel(entry: e, height: _groupH);
          }
          final item = e.item!;
          final left =
              factoryPoolFor(plan, item.code) -
              item.byWarehouse.entries.fold<double>(
                0,
                (s, en) => s + draft.qtyFor(en.key, en.value),
              );
          return SizedBox(
            height: _rowH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: theme.dividerColor, width: 0.5),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: _nameW,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        item.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: _factoryW,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          trimQty(left),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: left < 0
                                ? theme.colorScheme.error
                                : (left == 0
                                      ? theme.disabledColor
                                      : theme.colorScheme.primary),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '/${trimQty(factoryPoolFor(plan, item.code))}',
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        Widget rightCell(_Entry e) {
          if (e.item == null) return SizedBox(height: _groupH);
          final item = e.item!;
          return SizedBox(
            height: _rowH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: theme.dividerColor, width: 0.5),
                ),
              ),
              child: Row(
                children: [
                  for (final b in plan.branches)
                    SizedBox(
                      width: colW,
                      child: _QtyCell(
                        item: item.byWarehouse[b.warehouse],
                        qty: item.byWarehouse[b.warehouse] == null
                            ? 0
                            : draft.qtyFor(
                                b.warehouse,
                                item.byWarehouse[b.warehouse]!,
                              ),
                        edited:
                            item.byWarehouse[b.warehouse] != null &&
                            draft.isEdited(
                              b.warehouse,
                              item.byWarehouse[b.warehouse]!,
                            ),
                        flagged:
                            draft.result?.success == false &&
                            draft.result?.failedItemName == item.name &&
                            selected.contains(b.warehouse),
                        enabled: !draft.sending,
                        onSet: (qty) => ref
                            .read(replenishmentDraftProvider.notifier)
                            .setLinkedQty(plan, b.warehouse, item.code, qty),
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PlanHeader(plan: plan),
                    if (editedAll > 0) ...[
                      const SizedBox(height: 6),
                      _AllDraftBanner(
                        changed: editedAll,
                        enabled: !draft.sending,
                      ),
                    ],
                    if (draft.result != null) ...[
                      const SizedBox(height: 6),
                      SendResultCard(result: draft.result!),
                    ],
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            headerRow(),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(children: [for (final e in entries) leftCell(e)]),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _bodyScroll,
                        scrollDirection: Axis.horizontal,
                        child: Column(
                          children: [for (final e in entries) rightCell(e)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _MatrixSendBar(plan: plan),
          ],
        );
      },
    );
  }
}

class _Entry {
  _Entry.item(this.item)
    : title = '',
      icon = null,
      expanded = true,
      onTap = null,
      warn = false;

  _Entry.group(
    this.title,
    this.icon, {
    this.expanded = true,
    this.onTap,
    this.warn = false,
  }) : item = null;

  final _MatrixItem? item;
  final String title;
  final IconData? icon;
  final bool expanded;
  final VoidCallback? onTap;
  final bool warn;
}

/// A section title. Lives in the sticky column so it never scrolls sideways.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.entry, required this.height});

  final _Entry entry;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = entry.warn
        ? theme.colorScheme.error
        : theme.colorScheme.onSurface;
    return SizedBox(
      width: _nameW + _factoryW,
      height: height,
      child: InkWell(
        onTap: entry.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Icon(entry.icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              if (entry.onTap != null)
                Icon(
                  entry.expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BranchHeader extends ConsumerWidget {
  const _BranchHeader({
    required this.branch,
    required this.ticked,
    required this.onTick,
    required this.onOpen,
  });

  final ReplenishmentBranch branch;
  final bool ticked;
  final ValueChanged<bool> onTick;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final draft = ref.watch(replenishmentDraftProvider);
    final quantities = draft.quantitiesFor(branch);
    final totals = totalsFor(branch, quantities);
    final packing = packCartons(
      packLinesFor(branch, quantities),
      largeInHand: ref.watch(largeCartonsInHandProvider(branch.warehouse)),
    );
    final cartons = packing.cartons.length;
    final edited = draft.editedCount(branch);
    final jars =
        '${trimQty(totals.totalQty)} ${ar ? 'برطمان' : 'jars'}'
        '${cartons > 0 ? ' · 📦 $cartons' : ''}';

    return Container(
      decoration: BoxDecoration(
        color: ticked
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
            : null,
        border: BorderDirectional(
          start: BorderSide(color: theme.dividerColor, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Checkbox(
                visualDensity: VisualDensity.compact,
                value: ticked,
                onChanged: draft.sending ? null : (v) => onTick(v ?? false),
              ),
              Expanded(
                child: InkWell(
                  onTap: onOpen,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          branch.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Tooltip(
                        message: ar ? 'تفاصيل الفرع' : 'Branch details',
                        child: Icon(
                          Icons.open_in_new,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Text(
            jars,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium,
          ),
          if (edited > 0)
            InkWell(
              onTap: draft.sending
                  ? null
                  : () => _confirmReset(
                      context,
                      ref,
                      ar: ar,
                      warehouse: branch.warehouse,
                      name: branch.displayName,
                    ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.restart_alt,
                    size: 14,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 2),
                  Flexible(
                    child: Text(
                      ar ? 'رجوع للمقترح ($edited)' : 'Reset ($edited edited)',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              ar
                  ? '${branch.summary.itemsBelowCover} تحت التغطية'
                  : '${branch.summary.itemsBelowCover} below cover',
              style: theme.textTheme.labelSmall,
            ),
        ],
      ),
    );
  }
}

Future<void> _confirmReset(
  BuildContext context,
  WidgetRef ref, {
  required bool ar,
  String? warehouse,
  String? name,
}) async {
  final all = warehouse == null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ar ? 'رجوع للمقترح؟' : 'Reset to recommended?'),
      content: Text(
        all
            ? (ar
                  ? 'سيتم مسح كل التعديلات اليدوية لكل الفروع وعرض الكميات المقترحة.'
                  : 'This clears the numbers typed by hand for every branch and shows the recommended quantities.')
            : (ar
                  ? 'سيتم مسح التعديلات اليدوية لفرع $name وعرض الكميات المقترحة.'
                  : 'This clears the numbers typed by hand for $name and shows the recommended quantities.'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(ar ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(ar ? 'رجوع للمقترح' : 'Reset'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final notifier = ref.read(replenishmentDraftProvider.notifier);
  all ? notifier.resetAll() : notifier.resetBranch(warehouse);
}

class _AllDraftBanner extends ConsumerWidget {
  const _AllDraftBanner({required this.changed, required this.enabled});

  final int changed;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final text = ar
        ? 'مسودة: $changed ${changed == 1 ? 'صنف معدل' : 'أصناف معدلة'} يدويًا · محفوظة على هذا الجهاز'
        : 'Draft: $changed ${changed == 1 ? 'line' : 'lines'} changed by hand · saved on this phone';
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 4, 2),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.edit_note,
                  size: 20,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: enabled
                  ? () => _confirmReset(context, ref, ar: ar)
                  : null,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: Text(ar ? 'رجوع للمقترح (الكل)' : 'Reset all'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One item x one branch: -/qty/+ with the branch's Has and cover underneath.
class _QtyCell extends StatelessWidget {
  const _QtyCell({
    required this.item,
    required this.qty,
    required this.edited,
    required this.flagged,
    required this.enabled,
    required this.onSet,
  });

  final ReplenishmentItem? item;
  final double qty;
  final bool edited;
  final bool flagged;
  final bool enabled;
  final ValueChanged<double> onSet;

  Future<void> _typeQty(BuildContext context) async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final controller = TextEditingController(text: trimQty(qty));
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    final value = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          final text = controller.text.trim();
          final parsed = text.isEmpty ? 0.0 : double.tryParse(text);
          if (parsed == null) return;
          Navigator.of(dialogContext).pop(parsed < 0 ? 0.0 : parsed);
        }

        return AlertDialog(
          title: Text(item!.displayName),
          content: TextField(
            controller: controller,
            autofocus: true,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(ar ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(onPressed: submit, child: Text(ar ? 'تم' : 'OK')),
          ],
        );
      },
    );
    controller.dispose();
    if (value != null) onSet(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final it = item;
    if (it == null) {
      return Center(child: Text('—', style: theme.textTheme.bodyMedium));
    }
    final l10n = context.l10n;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cover = it.hasSalesHistory
        ? '${trimQty(it.daysOfCover!, decimals: 1)}${ar ? ' ي' : 'd'}'
        : '—';
    final has = '${ar ? 'عنده' : 'Has'} ${trimQty(it.onHand)} · $cover';

    Widget stepButton(IconData icon, String tip, double delta) => SizedBox(
      width: 30,
      height: 34,
      child: IconButton(
        tooltip: tip,
        padding: EdgeInsets.zero,
        iconSize: 22,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon),
        onPressed: enabled ? () => onSet(qty + delta) : null,
      ),
    );

    return Container(
      color: flagged
          ? theme.colorScheme.errorContainer
          : (edited
                ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
                : null),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              stepButton(
                Icons.remove_circle_outline,
                l10n.replenishmentQtyDecrease,
                -1,
              ),
              InkWell(
                onTap: enabled ? () => _typeQty(context) : null,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 32),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  alignment: Alignment.center,
                  child: Text(
                    trimQty(qty),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dotted,
                    ),
                  ),
                ),
              ),
              stepButton(
                Icons.add_circle_outline,
                l10n.replenishmentQtyIncrease,
                1,
              ),
            ],
          ),
          Text(
            has,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              color: it.stockIsNegative ? theme.colorScheme.error : null,
            ),
          ),
          if (edited)
            Text(
              ar
                  ? 'مقترح ${trimQty(it.sendNow)}'
                  : 'rec ${trimQty(it.sendNow)}',
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _MatrixSendBar extends ConsumerWidget {
  const _MatrixSendBar({required this.plan});

  final ReplenishmentPlan plan;

  List<ReplenishmentBranch> _targets(WidgetRef ref) {
    final selected = ref.read(selectedSendWarehousesProvider);
    final draft = ref.read(replenishmentDraftProvider);
    return [
      for (final b in plan.branches)
        if (selected.contains(b.warehouse) &&
            !totalsFor(b, draft.quantitiesFor(b)).isEmpty)
          b,
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final draft = ref.watch(replenishmentDraftProvider);
    final selected = ref.watch(selectedSendWarehousesProvider);

    var lines = 0;
    var jars = 0.0;
    var cartons = 0;
    var ready = 0;
    for (final b in plan.branches) {
      if (!selected.contains(b.warehouse)) continue;
      final q = draft.quantitiesFor(b);
      final t = totalsFor(b, q);
      if (t.isEmpty) continue;
      ready += 1;
      lines += t.lineCount;
      jars += t.totalQty;
      cartons += packCartons(
        packLinesFor(b, q),
        largeInHand: ref.watch(largeCartonsInHandProvider(b.warehouse)),
      ).cartons.length;
    }
    final canSend =
        !draft.sending && ready > 0 && plan.source.warehouse.isNotEmpty;

    final summary = selected.isEmpty
        ? (ar ? 'اختر فرعًا أو أكثر للإرسال' : 'Tick a branch to send to')
        : (ar
              ? '${selected.length} ${selected.length == 1 ? 'فرع' : 'فروع'} · $lines صنف · ${trimQty(jars)} برطمان'
              : '${selected.length} ${selected.length == 1 ? 'branch' : 'branches'} · $lines lines · ${trimQty(jars)} jars');

    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  // One branch ticked: the summary opens its packing guide,
                  // as the per-branch bar does.
                  onTap: ready == 1
                      ? () => showPackingGuide(context, _targets(ref).first)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            summary,
                            style: theme.textTheme.bodyMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (cartons > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '📦 $cartons',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                        if (ready == 1)
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            semanticLabel: l10n.replenishmentPackingGuide,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: canSend ? () => _send(context, ref) : null,
                icon: draft.sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.local_shipping, size: 18),
                label: Text(
                  ready > 1
                      ? '${l10n.replenishmentSendShort} ($ready)'
                      : l10n.replenishmentSendShort,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _send(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(replenishmentDraftProvider.notifier);
    final targets = _targets(ref);
    if (targets.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.replenishmentNothingToSend)),
      );
      return;
    }

    String cartonsFor(ReplenishmentBranch b) => cartonCountText(
      l10n,
      packCartons(
        packLinesFor(b, ref.read(replenishmentDraftProvider).quantitiesFor(b)),
        largeInHand: ref.read(largeCartonsInHandProvider(b.warehouse)),
      ),
    );

    String bodyFor(ReplenishmentBranch b) {
      final totals = totalsFor(
        b,
        ref.read(replenishmentDraftProvider).quantitiesFor(b),
      );
      final cartonsText = cartonsFor(b);
      return [
        l10n.replenishmentConfirmBody(
          totals.lineCount,
          trimQty(totals.totalQty),
          isolateLtr(plan.source.warehouse),
        ),
        if (cartonsText.isNotEmpty)
          l10n.replenishmentCartonsConfirmLine(cartonsText),
      ].join('\n\n');
    }

    final single = targets.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          single
              ? l10n.replenishmentConfirmTitle(targets.first.displayName)
              : (ar
                    ? 'إرسال إلى ${targets.length} فروع؟'
                    : 'Send to ${targets.length} branches?'),
        ),
        content: single
            ? Text(bodyFor(targets.first))
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final b in targets) ...[
                      Text(
                        b.displayName,
                        style: Theme.of(dialogContext).textTheme.titleSmall,
                      ),
                      Text(bodyFor(b)),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.replenishmentConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final sentNames = <String>[];
    for (final branch in targets) {
      final sent = await notifier.send(
        branch: branch,
        sourceWarehouse: plan.source.warehouse,
        confirmDuplicates: (dups) async {
          if (!context.mounted) return false;
          return showPossibleDuplicateDialog(
            context,
            duplicates: dups,
            confirming: false,
          );
        },
      );
      // A failed branch stops the run: its result card is on screen with the
      // numbers kept, and the branches after it stay ticked and unsent.
      if (!sent) break;
      sentNames.add(branch.displayName);
      ref.read(selectedSendWarehousesProvider.notifier).state = {
        for (final w in ref.read(selectedSendWarehousesProvider))
          if (w != branch.warehouse) w,
      };
    }
    if (sentNames.isEmpty) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          sentNames.length == 1
              ? l10n.replenishmentSentTitle(sentNames.first)
              : (ar
                    ? 'تم الإرسال إلى ${sentNames.length} فروع'
                    : 'Sent to ${sentNames.length} branches: ${sentNames.join(', ')}'),
        ),
      ),
    );
  }
}
