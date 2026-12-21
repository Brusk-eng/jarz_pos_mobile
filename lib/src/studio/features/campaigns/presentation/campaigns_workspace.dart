import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/layout/tab_workspace.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_chips.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../library/library_query.dart';
import '../../library/library_strings.dart';
import '../../library/presentation/library_toolbar.dart'
    show LibrarySearchField;
import '../campaigns_data.dart';
import '../campaigns_strings.dart';
import 'campaign_detail.dart';
import 'campaign_forms.dart';
import 'campaign_widgets.dart';

/// Library > Campaigns: the list (Active | Done, kind, search) and, beside it
/// on a wide window or as a full page on a phone, the campaign that is open
/// (`/library/campaign/:id`). The list state lives in the address.
class CampaignsWorkspace extends ConsumerWidget {
  const CampaignsWorkspace({super.key, required this.query, this.selectedId});

  final LibraryQuery query;

  /// The campaign open in the detail (`/library/campaign/:id`).
  final String? selectedId;

  String get _listPath => query.toLocation();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = LibraryStrings.of(context);
    final workspace = TabWorkspace(
      selectedId: selectedId,
      detailPath: (id) => Uri(
        path: '/library/campaign/$id',
        queryParameters: query.params,
      ).toString(),
      listBuilder: (context, selected, open) =>
          CampaignsList(query: query, selectedId: selected, onOpen: open),
      detailBuilder: (context, id) => CampaignDetail(
        key: ValueKey('campaign-detail-$id'),
        campaignId: id,
        listPath: _listPath,
      ),
    );

    // A phone with a campaign open: the campaign is the whole page.
    if (!context.isWideScreen && selectedId != null) {
      return Scaffold(body: SafeArea(child: workspace));
    }
    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: l.title,
      rootTab: true,
      screen: StudioScreen.pieces,
      showLanguageSwitch: true,
      body: Column(
        children: [
          CampaignsToolbar(query: query),
          Expanded(child: workspace),
        ],
      ),
    );
  }
}

/// The switch, the Active | Done chips, the kind filter, search and New.
class CampaignsToolbar extends ConsumerWidget {
  const CampaignsToolbar({super.key, required this.query});

  final LibraryQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = CampaignsStrings.of(context);
    final canManage = ref.watch(canManageCampaignsProvider);
    final kinds =
        ref.watch(campaignTopicsProvider).valueOrNull?.kinds ?? campaignKinds;
    void go(LibraryQuery next) => context.go(next.toLocation());
    final compact = MediaQuery.sizeOf(context).width < 600;
    final newButton = FilledButton.icon(
      key: const ValueKey('campaign-new'),
      onPressed: () => showNewCampaignDialog(context),
      icon: const Icon(Icons.add, size: 18),
      label: Text(t.newCampaign),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        StudioSpacing.sm,
        StudioSpacing.gutter,
        StudioSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The switch has its own row. On a phone it spans the width and New
          // campaign joins the filter row; from 600 dp it sits beside it.
          if (compact)
            const LibrarySectionSwitch(campaigns: true)
          else
            Row(
              children: [
                const LibrarySectionSwitch(campaigns: true),
                const Spacer(),
                if (canManage) newButton,
              ],
            ),
          const SizedBox(height: StudioSpacing.sm),
          Wrap(
            spacing: StudioSpacing.sm,
            runSpacing: StudioSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (compact && canManage) newButton,
              StudioChoiceChip(
                key: const ValueKey('campaigns-chip-active'),
                label: Text(t.active),
                selected: !query.campaignsDone,
                onSelected: (_) => go(query.copyWith(campaignsDone: false)),
              ),
              StudioChoiceChip(
                key: const ValueKey('campaigns-chip-done'),
                label: Text(t.done),
                selected: query.campaignsDone,
                onSelected: (_) => go(query.copyWith(campaignsDone: true)),
              ),
              PopupMenuButton<int>(
                key: const ValueKey('campaigns-kind'),
                tooltip: t.kindLabel,
                onSelected: (i) => go(
                  query.copyWith(campaignKind: i < 0 ? null : kinds[i].wire),
                ),
                itemBuilder: (_) => [
                  PopupMenuItem<int>(
                    key: const ValueKey('campaigns-kind-all'),
                    value: -1,
                    child: Text(t.allKinds),
                  ),
                  for (final (i, k) in kinds.indexed)
                    PopupMenuItem<int>(
                      key: ValueKey('campaigns-kind-$i'),
                      value: i,
                      child: Text(t.kind(k.wire)),
                    ),
                ],
                child: Chip(
                  label: Text(
                    query.campaignKind == null
                        ? t.kindLabel
                        : '${t.kindLabel}: ${t.kind(query.campaignKind!)}',
                  ),
                  avatar: const Icon(Icons.arrow_drop_down, size: 18),
                  backgroundColor: query.campaignKind == null
                      ? null
                      : StudioColors.softBlush,
                ),
              ),
              SizedBox(
                width: 240,
                child: LibrarySearchField(
                  query: query.q,
                  hint: t.searchHint,
                  onSubmit: (v) => go(query.copyWith(q: v)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The list column: one card per campaign, newest activity first.
class CampaignsList extends ConsumerWidget {
  const CampaignsList({
    super.key,
    required this.query,
    required this.selectedId,
    required this.onOpen,
  });

  final LibraryQuery query;
  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = CampaignsStrings.of(context);
    final args = CampaignListArgs(
      state: query.campaignsDone ? 'done' : 'active',
      kind: query.campaignKind,
      q: query.q,
    );
    final read = ref.watch(campaignListProvider(args));
    final value = read.isLoading && read.hasValue
        ? AsyncData<CampaignList>(read.requireValue)
        : read;
    return StudioAsyncView<CampaignList>(
      value: value,
      onRetry: () => ref.invalidate(campaignListProvider(args)),
      isEmpty: (_) => false,
      empty: const StudioEmptyConfig(purpose: '', firstStep: ''),
      builder: (context, d) {
        if (d.items.isEmpty) {
          final filtered = query.q.isNotEmpty || query.campaignKind != null;
          return Padding(
            padding: const EdgeInsets.all(StudioSpacing.xl),
            child: Center(
              child: Text(
                filtered
                    ? t.emptyFiltered
                    : (query.campaignsDone ? t.emptyDone : t.emptyActive),
                key: const ValueKey('campaigns-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView(
          key: const ValueKey('campaigns-list'),
          padding: const EdgeInsets.fromLTRB(
            StudioSpacing.gutter,
            StudioSpacing.sm,
            StudioSpacing.gutter,
            StudioSpacing.xl,
          ),
          children: [
            for (final r in d.items)
              CampaignCard(
                row: r,
                selected: r.id == selectedId,
                onOpen: () => onOpen(r.id),
              ),
          ],
        );
      },
    );
  }
}
