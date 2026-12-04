import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_routes.dart';
import '../../../core/localization/localization_extensions.dart';
import '../../../core/widgets/app_drawer.dart';
import '../data/checklists_repository.dart';
import '../models/checklist_models.dart';
import '../state/checklist_providers.dart';
import 'checklist_labels.dart';
import 'checklist_manage_screen.dart' show ChecklistErrorView;
import 'widgets/checklist_item_card.dart';
import 'widgets/checklist_photo.dart';
import 'widgets/checklist_sheets.dart';

/// `/checklist/compliance`: how each location is doing (today, 7 or 30
/// days), and the problems a manager must look at — missed, out-of-range
/// readings, and checkpoints running late. Gated on `can_manage`.
class ChecklistComplianceScreen extends ConsumerStatefulWidget {
  const ChecklistComplianceScreen({super.key});

  @override
  ConsumerState<ChecklistComplianceScreen> createState() =>
      _ChecklistComplianceScreenState();
}

class _ChecklistComplianceScreenState
    extends ConsumerState<ChecklistComplianceScreen> {
  ChecklistRangePreset _preset = ChecklistRangePreset.today;
  String? _location;

  ComplianceQuery _query(ChecklistContext ctx) {
    final business = ctx.businessDate ?? checklistBusinessDate(DateTime.now());
    final range = checklistRangeFor(_preset, business);
    return ComplianceQuery(from: range.from, to: range.to, location: _location);
  }

  Future<void> _openItem(ChecklistItem item, ComplianceQuery query) {
    return showChecklistItemDetailSheet(
      context,
      item,
      onUndo: item.isDone && item.canUndo
          ? () async {
              await ref.read(checklistsRepositoryProvider).undoItem(item.name);
              ref.invalidate(checklistComplianceProvider(query));
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ctxAsync = ref.watch(checklistContextProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.checklistComplianceTitle),
        actions: [
          if (ctxAsync.valueOrNull?.canManage ?? false)
            IconButton(
              tooltip: l10n.checklistManageTitle,
              icon: const Icon(Icons.edit_note),
              onPressed: () => context.push(AppRoutes.checklistManage),
            ),
        ],
      ),
      drawer: const AppDrawer(),
      body: ctxAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ChecklistErrorView(
          message: checklistErrorMessage(context, e),
          onRetry: () => ref.invalidate(checklistContextProvider),
        ),
        data: (ctx) {
          if (!ctx.canManage) {
            return ChecklistErrorView(
              icon: Icons.lock_outline,
              message: l10n.checklistManagersOnly,
            );
          }
          final query = _query(ctx);
          final report = ref.watch(checklistComplianceProvider(query));
          return RefreshIndicator(
            onRefresh: () =>
                ref.refresh(checklistComplianceProvider(query).future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
              children: [
                SegmentedButton<ChecklistRangePreset>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ChecklistRangePreset.today,
                      label: Text(l10n.checklistRangeToday),
                    ),
                    ButtonSegment(
                      value: ChecklistRangePreset.week,
                      label: Text(l10n.checklistRange7Days),
                    ),
                    ButtonSegment(
                      value: ChecklistRangePreset.month,
                      label: Text(l10n.checklistRange30Days),
                    ),
                  ],
                  selected: {_preset},
                  onSelectionChanged: (s) => setState(() => _preset = s.first),
                ),
                if (ctx.manageLocations.length > 1) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(l10n.checklistAllLocations),
                            selected: _location == null,
                            onSelected: (_) => setState(() => _location = null),
                          ),
                        ),
                        for (final l in ctx.manageLocations)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(l.display),
                              selected: _location == l.location,
                              onSelected: (_) =>
                                  setState(() => _location = l.location),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                ...report.when(
                  loading: () => const [
                    Padding(
                      padding: EdgeInsets.all(48),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                  error: (e, _) => [
                    ChecklistErrorView(
                      message: checklistErrorMessage(context, e),
                      onRetry: () =>
                          ref.invalidate(checklistComplianceProvider(query)),
                    ),
                  ],
                  data: (r) => _reportChildren(context, r, query),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _reportChildren(
    BuildContext context,
    ComplianceReport report,
    ComplianceQuery query,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final now = DateTime.now();

    Widget heading(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
      child: Text(
        text,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );

    if (report.locations.isEmpty && report.items.isEmpty) {
      return [
        ChecklistErrorView(
          icon: Icons.event_available,
          message: l10n.checklistComplianceEmpty,
        ),
      ];
    }

    return [
      for (final loc in report.locations)
        _LocationCard(
          location: loc,
          selected: _location == loc.location,
          onTap: () => setState(
            () => _location = _location == loc.location ? null : loc.location,
          ),
        ),
      heading(
        l10n.checklistProblems,
        color: report.problems.isEmpty ? null : checklistRed,
      ),
      if (report.problems.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.verified, color: checklistGreen),
              const SizedBox(width: 8),
              Text(l10n.checklistNoProblems),
            ],
          ),
        )
      else
        ...report.problems.map(
          (item) => _ProblemTile(item: item, onTap: () => _openItem(item, query)),
        ),
      if (report.items.isNotEmpty) ...[
        heading(l10n.checklistAllCheckpoints),
        ...report.items.map(
          (item) => ChecklistItemCard(
            item: item,
            now: now,
            showLocation: _location == null,
            onTap: () => _openItem(item, query),
          ),
        ),
      ],
    ];
  }
}

class _LocationCard extends StatelessWidget {
  final ComplianceLocation location;
  final bool selected;
  final VoidCallback onTap;

  const _LocationCard({
    required this.location,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final number = NumberFormat.decimalPattern(l10n.localeName);
    final percent = NumberFormat.percentPattern(l10n.localeName);
    final rate = location.rate;
    final color = rate == null
        ? scheme.outline
        : rate >= 0.9
        ? checklistGreen
        : rate >= 0.7
        ? checklistOrange
        : checklistRed;

    Widget count(IconData icon, String text, Color c) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: c),
          const SizedBox(width: 3),
          Text(text, style: TextStyle(color: c)),
        ],
      ),
    );
    String n(int v) => number.format(v);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      location.display,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    rate == null ? '—' : percent.format(rate),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: rate ?? 0,
                  minHeight: 10,
                  color: color,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                runSpacing: 4,
                children: [
                  count(
                    Icons.check_circle,
                    l10n.checklistCountDone(n(location.done), n(location.total)),
                    checklistGreen,
                  ),
                  if (location.late > 0)
                    count(
                      Icons.schedule,
                      l10n.checklistCountLate(n(location.late)),
                      checklistOrange,
                    ),
                  if (location.missed > 0)
                    count(
                      Icons.cancel,
                      l10n.checklistCountMissed(n(location.missed)),
                      checklistRed,
                    ),
                  if (location.outOfRange > 0)
                    count(
                      Icons.warning_rounded,
                      l10n.checklistCountOutOfRange(n(location.outOfRange)),
                      checklistRed,
                    ),
                  if (location.pending > 0)
                    count(
                      Icons.radio_button_unchecked,
                      l10n.checklistCountPending(n(location.pending)),
                      scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProblemTile extends StatelessWidget {
  final ChecklistItem item;
  final VoidCallback onTap;

  const _ProblemTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = DateTime.now();
    final (icon, label) = item.isMissed
        ? (Icons.cancel, l10n.checklistMissed)
        : item.outOfRange
        ? (Icons.warning_rounded, l10n.checklistOutOfRangeShort)
        : (Icons.schedule, l10n.checklistOverdue);

    final lines = <String>[
      [
        label,
        if (item.locationDisplay.isNotEmpty) item.locationDisplay,
        if (item.periodStart != null) checklistDateText(l10n, item.periodStart!),
      ].join(' · '),
      if (item.value != null)
        [
          checklistValueText(item),
          if (item.doneByDisplay.isNotEmpty) item.doneByDisplay,
          if (item.doneAt != null) checklistStampText(l10n, item.doneAt!, now),
        ].join(' · '),
    ];

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          icon,
          color: item.outOfRange && !item.isMissed
              ? checklistOrange
              : checklistRed,
          size: 30,
        ),
        title: Text(
          item.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(lines.join('\n')),
        isThreeLine: lines.length > 1,
        trailing: item.hasPhoto
            ? ChecklistPhotoView(
                itemName: item.name,
                height: 48,
                width: 48,
              )
            : const Icon(Icons.chevron_right),
      ),
    );
  }
}
