import 'package:flutter/material.dart';

import '../../data/assistant_models.dart';
import '../assistant_strings.dart';

IconData studioAssistantKindIcon(String? kind) => switch (kind) {
  StudioAssistantKind.idea => Icons.lightbulb_outline,
  StudioAssistantKind.task => Icons.checklist,
  StudioAssistantKind.taskDone => Icons.task_alt,
  StudioAssistantKind.shoot => Icons.videocam_outlined,
  StudioAssistantKind.shotNote => Icons.sticky_note_2_outlined,
  StudioAssistantKind.comment => Icons.chat_bubble_outline,
  StudioAssistantKind.reference => Icons.bookmarks_outlined,
  StudioAssistantKind.ask => Icons.help_outline,
  StudioAssistantKind.briefing => Icons.wb_sunny_outlined,
  StudioAssistantKind.study => Icons.query_stats,
  StudioAssistantKind.pieceNew => Icons.add_box_outlined,
  StudioAssistantKind.pieceEdit => Icons.edit_outlined,
  StudioAssistantKind.pieceMove => Icons.drive_file_move_outlined,
  StudioAssistantKind.postPlan => Icons.event_available_outlined,
  StudioAssistantKind.postMove => Icons.update,
  StudioAssistantKind.postWont => Icons.event_busy_outlined,
  StudioAssistantKind.postPosted => Icons.publish_outlined,
  StudioAssistantKind.resultsRead => Icons.insights_outlined,
  StudioAssistantKind.shootEdit => Icons.video_settings_outlined,
  StudioAssistantKind.approve => Icons.verified_outlined,
  StudioAssistantKind.sendBack => Icons.undo,
  StudioAssistantKind.decide => Icons.gavel_outlined,
  StudioAssistantKind.ideaKeep => Icons.bookmark_added_outlined,
  StudioAssistantKind.ideaDrop => Icons.bookmark_remove_outlined,
  StudioAssistantKind.paid => Icons.campaign_outlined,
  StudioAssistantKind.caption => Icons.short_text,
  StudioAssistantKind.script => Icons.description_outlined,
  StudioAssistantKind.shotListFromRef => Icons.format_list_numbered,
  _ => Icons.auto_awesome,
};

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

class AssistantModeWeek extends AssistantModeChoice {
  const AssistantModeWeek();
}

class AssistantModeKind extends AssistantModeChoice {
  const AssistantModeKind(this.kind);
  final String kind;
}

/// Auto, Briefing, then ONLY the kinds `assistant.bootstrap` allows this
/// person (their role's gate, decided by the server).
Future<AssistantModeChoice?> showStudioAssistantModeSheet(
  BuildContext context, {
  required List<String> allowedKinds,
  required String? selectedKind,
  required bool briefingAllowed,
  required bool briefingEnabled,
}) => showModalBottomSheet<AssistantModeChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (ctx) => _ModeSheet(
    allowedKinds: allowedKinds,
    selectedKind: selectedKind,
    briefingAllowed: briefingAllowed,
    briefingEnabled: briefingEnabled,
  ),
);

const _groups = <(String, List<String>)>[
  ('capture', StudioAssistantKind.groupCapture),
  ('plan', StudioAssistantKind.groupPlan),
  ('decide', StudioAssistantKind.groupDecide),
  ('create', StudioAssistantKind.groupCreate),
  ('ask', StudioAssistantKind.groupAsk),
];

class _ModeSheet extends StatelessWidget {
  const _ModeSheet({
    required this.allowedKinds,
    required this.selectedKind,
    required this.briefingAllowed,
    required this.briefingEnabled,
  });
  final List<String> allowedKinds;
  final String? selectedKind;
  final bool briefingAllowed;
  final bool briefingEnabled;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    Widget tile({
      required Key key,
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
              s.studioAssistantModeSheetTitle,
              style: theme.textTheme.titleMedium,
            ),
          ),
          tile(
            key: const ValueKey('mode-auto'),
            icon: Icons.auto_awesome,
            label: s.studioAssistantKindAuto,
            selected: selectedKind == null,
            choice: const AssistantModeAuto(),
          ),
          if (briefingAllowed)
            tile(
              key: const ValueKey('mode-briefing'),
              icon: studioAssistantKindIcon(StudioAssistantKind.briefing),
              label: s.studioAssistantKindBriefing,
              selected: false,
              choice: const AssistantModeBriefing(),
              enabled: briefingEnabled,
            ),
          for (final (group, kinds) in _groups)
            if (kinds.any(allowedKinds.contains) ||
                (group == 'ask' && briefingAllowed)) ...[
              Padding(
                key: ValueKey('mode-group-$group'),
                padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 2),
                child: Text(
                  s.groupTitle(group),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              for (final kind in kinds)
                if (allowedKinds.contains(kind))
                  tile(
                    key: ValueKey('mode-$kind'),
                    icon: studioAssistantKindIcon(kind),
                    label: s.kindLabel(kind),
                    selected: selectedKind == kind,
                    choice: AssistantModeKind(kind),
                  ),
              if (group == 'ask' && briefingAllowed)
                tile(
                  key: const ValueKey('mode-week'),
                  icon: Icons.date_range_outlined,
                  label: s.studioAssistantKindWeek,
                  selected: false,
                  choice: const AssistantModeWeek(),
                  enabled: briefingEnabled,
                ),
            ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
