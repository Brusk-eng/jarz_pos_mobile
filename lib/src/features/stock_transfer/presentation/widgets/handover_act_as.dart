import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/stock_handover_models.dart';
import '../../state/stock_handover_providers.dart';

// Strings are inline (not `.arb`) on purpose: a new `.arb` key forces a full
// APK release instead of a Shorebird patch. Same pattern as
// `handover_history_sheet.dart`.
bool _isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

String _actingAsTitle(BuildContext context) =>
    _isArabic(context) ? 'التصرف بصفة' : 'Acting as';

String _managerLabel(BuildContext context) =>
    _isArabic(context) ? 'مدير (صلاحياتي الفعلية)' : 'Manager (my own roles)';

/// `Test mode: acting as <label>`.
String handoverTestModeText(BuildContext context, String label) =>
    _isArabic(context)
        ? 'وضع الاختبار: تتصرف بصفة $label'
        : 'Test mode: acting as $label';

String _stopLabel(BuildContext context) =>
    _isArabic(context) ? 'إيقاف' : 'Stop';

/// The options the picker offers: the server's `switch_options`, with the
/// "manager" (no switch) entry always present and first, so a tester can
/// always switch back even when `get_context` failed under a switch.
List<HandoverSwitchOption> handoverSwitchMenuOptions(HandoverContext? ctx) {
  final options = ctx?.switchOptions ?? const <HandoverSwitchOption>[];
  final manager = options.firstWhere(
    (o) => !o.isSwitched,
    orElse: () => HandoverSwitchOption.manager,
  );
  return [manager, ...options.where((o) => o.isSwitched)];
}

/// Whether the "Acting as" picker is shown: only for a `JARZ Side Tester`
/// (`can_switch_side`), or while a switch is in force (so a failed context
/// load under a switch can still be undone).
bool showHandoverActAsPicker(HandoverContext? ctx, HandoverSwitchOption actAs) =>
    (ctx?.canSwitchSide ?? false) || actAs.isSwitched;

/// Applies [option]: the providers watching `handoverActAsKeyProvider`
/// reload on their own; the explicit invalidation also drops any cached
/// list family entries that nothing is watching right now.
void selectHandoverActAs(WidgetRef ref, HandoverSwitchOption option) {
  ref.read(handoverActAsProvider.notifier).select(option);
  ref.invalidate(stockHandoverContextProvider);
  ref.invalidate(stockHandoverListsProvider);
  ref.invalidate(transitBoardProvider);
}

/// App bar action: the tester's "Acting as" picker. Renders nothing for
/// everyone else.
class HandoverActAsPicker extends ConsumerWidget {
  const HandoverActAsPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(stockHandoverContextProvider).valueOrNull;
    final actAs = ref.watch(handoverActAsProvider);
    if (!showHandoverActAsPicker(ctx, actAs)) return const SizedBox.shrink();
    final options = handoverSwitchMenuOptions(ctx);
    final theme = Theme.of(context);

    return PopupMenuButton<HandoverSwitchOption>(
      key: const ValueKey('handover-act-as-picker'),
      tooltip: _actingAsTitle(context),
      icon: Icon(
        Icons.switch_account_outlined,
        color: actAs.isSwitched ? Colors.deepOrange.shade700 : null,
      ),
      onSelected: (option) {
        if (option.key == actAs.key) return;
        selectHandoverActAs(ref, option);
      },
      itemBuilder: (menuCtx) => [
        PopupMenuItem<HandoverSwitchOption>(
          enabled: false,
          child: Text(
            _actingAsTitle(context),
            style: theme.textTheme.labelLarge,
          ),
        ),
        for (final o in options)
          CheckedPopupMenuItem<HandoverSwitchOption>(
            value: o,
            checked: o.key == actAs.key,
            child: Text(
              !o.isSwitched
                  ? (o.label.isEmpty || o.label == kHandoverActAsManager
                      ? _managerLabel(context)
                      : o.label)
                  : o.label,
            ),
          ),
      ],
    );
  }
}

/// The coloured `Test mode: acting as <label>` strip shown at the top of the
/// screen while a side switch is in force. Renders nothing otherwise.
class HandoverTestModeBanner extends ConsumerWidget {
  const HandoverTestModeBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actAs = ref.watch(handoverActAsProvider);
    if (!actAs.isSwitched) return const SizedBox.shrink();
    final served = ref.watch(stockHandoverContextProvider).valueOrNull?.actingAs;
    final label = (served != null && served.key == actAs.key && served.label.isNotEmpty)
        ? served.label
        : actAs.label;
    final color = Colors.deepOrange.shade700;

    return Material(
      key: const ValueKey('handover-test-mode-banner'),
      color: Colors.deepOrange.shade50,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: color, width: 1.5)),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
        child: Row(
          children: [
            Icon(Icons.science_outlined, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                handoverTestModeText(context, label),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            TextButton(
              onPressed: () =>
                  selectHandoverActAs(ref, HandoverSwitchOption.manager),
              style: TextButton.styleFrom(foregroundColor: color),
              child: Text(_stopLabel(context)),
            ),
          ],
        ),
      ),
    );
  }
}
