import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_routes.dart';
import '../../../core/localization/localization_extensions.dart';
import '../../../core/widgets/app_drawer.dart';
import '../data/checklists_repository.dart';
import '../models/checklist_models.dart';
import '../state/checklist_providers.dart';
import 'checklist_labels.dart';
import 'checklist_template_form.dart';

/// `/checklist/manage`: every checkpoint the caller may manage, grouped by
/// location (person checkpoints in their own group), each with an on/off
/// switch, and a button to add one. Gated on `can_manage` from the server.
class ChecklistManageScreen extends ConsumerStatefulWidget {
  const ChecklistManageScreen({super.key});

  @override
  ConsumerState<ChecklistManageScreen> createState() =>
      _ChecklistManageScreenState();
}

class _ChecklistManageScreenState extends ConsumerState<ChecklistManageScreen> {
  final Set<String> _toggling = {};

  Future<void> _edit(ChecklistContext ctx, [ChecklistTemplate? template]) async {
    final saved = await Navigator.of(context).push<ChecklistTemplate>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ChecklistTemplateForm(checklistContext: ctx, initial: template),
      ),
    );
    if (saved == null || !mounted) return;
    ref.invalidate(checklistTemplatesProvider);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.checklistTemplateSaved)));
  }

  Future<void> _toggle(ChecklistTemplate template, bool active) async {
    final name = template.name;
    if (name == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _toggling.add(name));
    try {
      await ref
          .read(checklistsRepositoryProvider)
          .setTemplateActive(name, active);
      ref.invalidate(checklistTemplatesProvider);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(checklistErrorMessage(context, e))),
      );
    } finally {
      if (mounted) setState(() => _toggling.remove(name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ctxAsync = ref.watch(checklistContextProvider);
    final ctx = ctxAsync.valueOrNull;
    final canManage = ctx?.canManage ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.checklistManageTitle),
        actions: [
          if (canManage)
            IconButton(
              tooltip: l10n.checklistComplianceTitle,
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () => context.push(AppRoutes.checklistCompliance),
            ),
          IconButton(
            tooltip: l10n.commonRetry,
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(checklistContextProvider);
              ref.invalidate(checklistTemplatesProvider);
            },
          ),
        ],
      ),
      drawer: const AppDrawer(),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => _edit(ctx!),
              icon: const Icon(Icons.add),
              label: Text(l10n.checklistNewTemplate),
            )
          : null,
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
          return _TemplatesList(
            ctx: ctx,
            toggling: _toggling,
            onEdit: (t) => _edit(ctx, t),
            onToggle: _toggle,
          );
        },
      ),
    );
  }
}

class _TemplatesList extends ConsumerWidget {
  final ChecklistContext ctx;
  final Set<String> toggling;
  final ValueChanged<ChecklistTemplate> onEdit;
  final Future<void> Function(ChecklistTemplate, bool) onToggle;

  const _TemplatesList({
    required this.ctx,
    required this.toggling,
    required this.onEdit,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(checklistTemplatesProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ChecklistErrorView(
        message: checklistErrorMessage(context, e),
        onRetry: () => ref.invalidate(checklistTemplatesProvider),
      ),
      data: (templates) {
        if (templates.isEmpty) {
          return ChecklistErrorView(
            icon: Icons.playlist_add_check,
            message: l10n.checklistNoTemplates,
          );
        }
        // One group per location, in the order the server lists the
        // caller's locations; a template on three branches shows in each.
        final groups = <String, List<ChecklistTemplate>>{};
        final people = <ChecklistTemplate>[];
        for (final t in templates) {
          if (t.targetsPeople) {
            people.add(t);
            continue;
          }
          for (final loc in t.locations) {
            groups.putIfAbsent(loc, () => []).add(t);
          }
        }
        final order = [
          ...ctx.manageLocations.map((l) => l.location),
          ...groups.keys.where(
            (k) => !ctx.manageLocations.any((l) => l.location == k),
          ),
        ].where(groups.containsKey).toList();

        Widget tile(ChecklistTemplate t) {
          final busy = toggling.contains(t.name);
          final subtitleParts = [
            checklistScheduleLabel(l10n, t),
            if (t.targetsPeople) t.users.map(ctx.userLabel).join(', '),
          ];
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListTile(
              onTap: () => onEdit(t),
              leading: Icon(
                t.isReading ? Icons.thermostat : Icons.check_box_outlined,
                color: t.active ? null : Theme.of(context).disabledColor,
              ),
              title: Text(
                t.title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: t.active ? null : Theme.of(context).disabledColor,
                ),
              ),
              subtitle: Text(
                subtitleParts.where((p) => p.isNotEmpty).join('\n'),
              ),
              isThreeLine: t.targetsPeople,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (t.photoRequired)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(end: 4),
                      child: Icon(Icons.photo_camera_outlined, size: 20),
                    ),
                  busy
                      ? const SizedBox(
                          width: 48,
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : Switch(
                          value: t.active,
                          onChanged: t.name == null
                              ? null
                              : (v) => onToggle(t, v),
                        ),
                ],
              ),
            ),
          );
        }

        Widget header(IconData icon, String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 8),
              Text(
                text,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        );

        return RefreshIndicator(
          onRefresh: () => ref.refresh(checklistTemplatesProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final loc in order) ...[
                header(Icons.store_outlined, ctx.labelFor(loc)),
                ...groups[loc]!.map(tile),
              ],
              if (people.isNotEmpty) ...[
                header(Icons.people_outline, l10n.checklistTargetPeople),
                ...people.map(tile),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A centred icon, sentence and optional retry, for empty and error states.
class ChecklistErrorView extends StatelessWidget {
  final String message;
  final IconData icon;
  final VoidCallback? onRetry;

  const ChecklistErrorView({
    super.key,
    required this.message,
    this.icon = Icons.cloud_off,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.commonRetry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
