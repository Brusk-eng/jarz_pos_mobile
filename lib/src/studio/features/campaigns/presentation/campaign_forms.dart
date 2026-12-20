import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../settings/data/settings_repository.dart';
import '../campaigns_data.dart';
import '../campaigns_strings.dart';
import 'campaign_widgets.dart';

/// The Close dialog: a checkbox "Mark the rest Not used". Returns that choice
/// when the person confirms, null when they cancel.
Future<bool?> askCloseCampaign(BuildContext context) =>
    showDialog<bool>(context: context, builder: (_) => const _CloseDialog());

class _CloseDialog extends StatefulWidget {
  const _CloseDialog();

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  bool _markRest = false;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    return AlertDialog(
      key: const ValueKey('campaign-close-dialog'),
      title: Text(t.closeTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.closeBody),
          const SizedBox(height: StudioSpacing.sm),
          CheckboxListTile(
            key: const ValueKey('campaign-mark-rest'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _markRest,
            onChanged: (v) => setState(() => _markRest = v ?? false),
            title: Text(t.markRestNotUsed),
            subtitle: Text(t.markRestHint),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('campaign-close-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('campaign-close-confirm'),
          onPressed: () => Navigator.of(context).pop(_markRest),
          child: Text(t.confirmClose),
        ),
      ],
    );
  }
}

/// The edit form (the pencil): flavour, launch, owner, drive folder, note.
Future<void> editCampaign(BuildContext context, Campaign c) => showDialog<void>(
  context: context,
  builder: (_) => _EditDialog(campaign: c),
);

class _EditDialog extends ConsumerStatefulWidget {
  const _EditDialog({required this.campaign});

  final Campaign campaign;

  @override
  ConsumerState<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends ConsumerState<_EditDialog> {
  late String? _flavour = widget.campaign.flavour?.id;
  late String? _launch = widget.campaign.launch?.id;
  late String? _owner = widget.campaign.owner?.key;
  late final _folder = TextEditingController(
    text: widget.campaign.driveFolder ?? '',
  );
  late final _note = TextEditingController(text: widget.campaign.note ?? '');
  bool _busy = false;

  @override
  void dispose() {
    _folder.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = CampaignsStrings.of(context);
    final c = widget.campaign;
    final fields = <String, dynamic>{
      if (_flavour != c.flavour?.id) 'flavour': _flavour,
      if (_launch != c.launch?.id) 'launch': _launch,
      if (_owner != c.owner?.key) 'owner': _owner,
      if (_folder.text.trim() != (c.driveFolder ?? ''))
        'drive_folder': _folder.text.trim(),
      if (_note.text.trim() != (c.note ?? '')) 'note': _note.text.trim(),
    };
    if (fields.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(campaignsRepositoryProvider).update(c.id, fields);
      ref.invalidate(campaignProvider(c.id));
      ref.invalidate(campaignListProvider);
      showStudioToast(t.savedDone);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      showStudioToast(studioErrorMessage(e, ar: t.ar));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final flavours = ref.watch(flavoursProvider).valueOrNull ?? const [];
    final moments = [
      for (final m in ref.watch(momentsProvider).valueOrNull ?? const [])
        if (m.kind == MomentKind.launch) m,
    ];
    final people = ref.watch(peopleProvider).valueOrNull ?? const [];
    return AlertDialog(
      key: const ValueKey('campaign-edit-dialog'),
      title: Text(t.editTitle),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String?>(
                key: const ValueKey('campaign-edit-flavour'),
                isExpanded: true,
                initialValue: flavours.any((f) => f.id == _flavour)
                    ? _flavour
                    : null,
                decoration: InputDecoration(labelText: t.flavour),
                items: [
                  DropdownMenuItem(value: null, child: Text(t.none)),
                  for (final f in flavours)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (v) => setState(() => _flavour = v),
              ),
              const SizedBox(height: StudioSpacing.sm),
              DropdownButtonFormField<String?>(
                key: const ValueKey('campaign-edit-launch'),
                isExpanded: true,
                initialValue: moments.any((m) => m.id == _launch)
                    ? _launch
                    : null,
                decoration: InputDecoration(labelText: t.launchMoment),
                items: [
                  DropdownMenuItem(value: null, child: Text(t.none)),
                  for (final m in moments)
                    DropdownMenuItem(value: m.id, child: Text(m.title)),
                ],
                onChanged: (v) => setState(() => _launch = v),
              ),
              const SizedBox(height: StudioSpacing.sm),
              DropdownButtonFormField<String?>(
                key: const ValueKey('campaign-edit-owner'),
                isExpanded: true,
                initialValue: people.any((p) => p.key == _owner)
                    ? _owner
                    : null,
                decoration: InputDecoration(labelText: t.owner),
                items: [
                  DropdownMenuItem(value: null, child: Text(t.none)),
                  for (final p in people)
                    DropdownMenuItem(value: p.key, child: Text(p.fullName)),
                ],
                onChanged: (v) => setState(() => _owner = v),
              ),
              const SizedBox(height: StudioSpacing.sm),
              TextField(
                key: const ValueKey('campaign-edit-folder'),
                controller: _folder,
                decoration: InputDecoration(labelText: t.driveFolder),
              ),
              const SizedBox(height: StudioSpacing.sm),
              TextField(
                key: const ValueKey('campaign-edit-note'),
                controller: _note,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: t.note,
                  hintText: t.noteHint,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('campaign-edit-save'),
          onPressed: _busy ? null : _save,
          child: Text(t.save),
        ),
      ],
    );
  }
}

/// New campaign (founder and lead): topic and kind from the server's lists,
/// the rest optional. When an open campaign has the same topic and kind the
/// server answers `similar` and nothing is made until the person picks one of
/// those ("Add to this one instead?") or confirms a new one.
Future<void> showNewCampaignDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _NewDialog());

class _NewDialog extends ConsumerStatefulWidget {
  const _NewDialog();

  @override
  ConsumerState<_NewDialog> createState() => _NewDialogState();
}

class _NewDialogState extends ConsumerState<_NewDialog> {
  String? _topic;
  String? _kind;
  String? _flavour;
  String? _launch;
  final _folder = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  List<CampaignRow> _similar = const [];

  /// One idempotency key per attempt of the same form.
  final String _requestId = const Uuid().v4();

  @override
  void dispose() {
    _folder.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _create({bool confirmNew = false}) async {
    final t = CampaignsStrings.of(context);
    if (_topic == null || _kind == null) {
      showStudioToast(_topic == null ? t.pickTopic : t.pickKind);
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(campaignsRepositoryProvider)
          .create(
            topic: _topic!,
            kind: _kind!,
            flavour: _flavour,
            launch: _launch,
            driveFolder: _folder.text.trim().isEmpty
                ? null
                : _folder.text.trim(),
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            confirmNew: confirmNew,
            requestId: _requestId,
          );
      if (!mounted) return;
      if (r.isSimilar) {
        setState(() {
          _similar = r.similar;
          _busy = false;
        });
        return;
      }
      ref.invalidate(campaignListProvider);
      showStudioToast(t.createdDone);
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.go('/library/campaign/${r.campaign!.id}?view=campaigns');
    } catch (e) {
      showStudioToast(studioErrorMessage(e, ar: t.ar));
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openExisting(CampaignRow row) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go('/library/campaign/${row.id}?view=campaigns');
  }

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final topics = ref.watch(campaignTopicsProvider).valueOrNull;
    final flavours = ref.watch(flavoursProvider).valueOrNull ?? const [];
    final moments = [
      for (final m in ref.watch(momentsProvider).valueOrNull ?? const [])
        if (m.kind == MomentKind.launch) m,
    ];
    final kinds = [
      for (final k
          in topics?.kinds.isNotEmpty == true ? topics!.kinds : campaignKinds)
        k.wire,
    ];
    return AlertDialog(
      key: const ValueKey('campaign-new-dialog'),
      title: Text(t.newCampaign),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_similar.isNotEmpty) ...[
                Text(
                  t.similarTitle,
                  key: const ValueKey('campaign-similar-title'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: StudioSpacing.xs),
                Text(t.similarBody),
                const SizedBox(height: StudioSpacing.sm),
                for (final s in _similar)
                  Card(
                    key: ValueKey('campaign-similar-${s.id}'),
                    child: ListTile(
                      title: Text(s.title),
                      subtitle: Text(t.piecesCount(s.totals.pieces)),
                      trailing: TextButton(
                        key: ValueKey('campaign-similar-open-${s.id}'),
                        onPressed: () => _openExisting(s),
                        child: Text(t.openThis),
                      ),
                    ),
                  ),
              ] else ...[
                DropdownButtonFormField<String>(
                  key: const ValueKey('campaign-new-topic'),
                  initialValue: _topic,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t.topic),
                  hint: Text(t.pickTopic),
                  items: [
                    for (final x in topics?.topics ?? const <String>[])
                      DropdownMenuItem(value: x, child: Text(x)),
                  ],
                  onChanged: (v) => setState(() => _topic = v),
                ),
                const SizedBox(height: StudioSpacing.sm),
                DropdownButtonFormField<String>(
                  key: const ValueKey('campaign-new-kind'),
                  initialValue: _kind,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t.kindLabel),
                  hint: Text(t.pickKind),
                  items: [
                    for (final k in kinds)
                      DropdownMenuItem(value: k, child: Text(t.kind(k))),
                  ],
                  onChanged: (v) => setState(() => _kind = v),
                ),
                const SizedBox(height: StudioSpacing.sm),
                DropdownButtonFormField<String?>(
                  key: const ValueKey('campaign-new-flavour'),
                  initialValue: _flavour,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: '${t.flavour} (${t.optional})',
                  ),
                  items: [
                    DropdownMenuItem(value: null, child: Text(t.none)),
                    for (final f in flavours)
                      DropdownMenuItem(value: f.id, child: Text(f.name)),
                  ],
                  onChanged: (v) => setState(() => _flavour = v),
                ),
                const SizedBox(height: StudioSpacing.sm),
                DropdownButtonFormField<String?>(
                  key: const ValueKey('campaign-new-launch'),
                  initialValue: _launch,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: '${t.launchMoment} (${t.optional})',
                  ),
                  items: [
                    DropdownMenuItem(value: null, child: Text(t.none)),
                    for (final m in moments)
                      DropdownMenuItem(value: m.id, child: Text(m.title)),
                  ],
                  onChanged: (v) => setState(() => _launch = v),
                ),
                const SizedBox(height: StudioSpacing.sm),
                TextField(
                  key: const ValueKey('campaign-new-folder'),
                  controller: _folder,
                  decoration: InputDecoration(
                    labelText: '${t.driveFolder} (${t.optional})',
                  ),
                ),
                const SizedBox(height: StudioSpacing.sm),
                TextField(
                  key: const ValueKey('campaign-new-note'),
                  controller: _note,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: '${t.note} (${t.optional})',
                    hintText: t.noteHint,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        if (_similar.isNotEmpty)
          FilledButton(
            key: const ValueKey('campaign-create-new-one'),
            onPressed: _busy ? null : () => _create(confirmNew: true),
            child: Text(t.createNewOne),
          )
        else
          FilledButton(
            key: const ValueKey('campaign-create'),
            onPressed: _busy ? null : _create,
            child: Text(t.create),
          ),
      ],
    );
  }
}

/// A dialog that picks the campaign a piece moves to (founder and lead).
/// Returns the campaign id, [noCampaignId] for "no campaign", or null when
/// cancelled.
const noCampaignId = '';

Future<String?> pickCampaign(BuildContext context, {String? currentId}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PickDialog(currentId: currentId),
    );

class _PickDialog extends ConsumerWidget {
  const _PickDialog({this.currentId});

  final String? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = CampaignsStrings.of(context);
    final list = ref.watch(campaignListProvider(const CampaignListArgs()));
    final items = list.valueOrNull?.items ?? const <CampaignRow>[];
    return AlertDialog(
      key: const ValueKey('campaign-pick-dialog'),
      title: Text(t.movePiece),
      content: SizedBox(
        width: 420,
        child: list.isLoading && !list.hasValue
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final c in items)
                    ListTile(
                      key: ValueKey('campaign-pick-${c.id}'),
                      selected: c.id == currentId,
                      title: Text(c.title),
                      subtitle: Text(t.piecesCount(c.totals.pieces)),
                      trailing: c.noDate
                          ? CampaignPill(label: t.onHoldNoDate, gold: true)
                          : null,
                      onTap: () => Navigator.of(context).pop(c.id),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
      ],
    );
  }
}
