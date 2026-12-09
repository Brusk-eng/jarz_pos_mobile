import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/localized_formatters.dart';
import '../../../core/localization/user_error_message.dart';
import '../../../core/utils/responsive_utils.dart';
import '../../shift/models/shift_models.dart';
import '../../shift/presentation/widgets/shift_close_blockers_text.dart';
import '../data/shift_monitor_repository.dart';
import '../models/shift_monitor_models.dart';
import 'providers/shift_monitor_providers.dart';

/// Lets a manager allow one open shift to close past the items open on its
/// branch right now (negative stock, unconfirmed receipts...).
///
/// Unlike `ForceCloseShiftDialog`, the manager counts nothing: the staff
/// member who opened the shift closes it themselves with their own blind
/// count. The allowance covers only the items listed here; anything that
/// opens afterwards blocks the close again until a manager allows it.
class AllowCloseShiftDialog extends ConsumerStatefulWidget {
  const AllowCloseShiftDialog({super.key, required this.openingEntry});

  final String openingEntry;

  /// The user the allowance was recorded for (the opener's name), or null
  /// when the dialog was cancelled.
  static Future<String?> show(BuildContext context, String openingEntry) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AllowCloseShiftDialog(openingEntry: openingEntry),
    );
  }

  @override
  ConsumerState<AllowCloseShiftDialog> createState() =>
      _AllowCloseShiftDialogState();
}

class _AllowCloseShiftDialogState extends ConsumerState<AllowCloseShiftDialog> {
  static const minReasonLength = 3;

  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();

  ForceClosePreview? _preview;
  String? _error;
  bool _loading = true;
  bool _submitting = false;

  bool get _blocked => _preview?.closeBlockers.blocked == true;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    try {
      final preview = await ref
          .read(shiftMonitorRepositoryProvider)
          .fetchForceClosePreview(widget.openingEntry);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorText(error);
        _loading = false;
      });
    }
  }

  /// The server's own refusal ("Nothing is blocking this shift", "Shift is
  /// not open"...) says what happened; the shared presenter would turn most
  /// of them into a generic line.
  String _errorText(Object error) {
    final l10n = context.l10n;
    final presented = context.userErrorMessage(error);
    final generic = presented == l10n.userErrorUnexpected ||
        presented == l10n.userErrorValidationFallback;
    if (!generic) return presented;
    return detailedServerMessage(error) ?? presented;
  }

  Future<void> _submit() async {
    final preview = _preview;
    if (preview == null || !_blocked) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(shiftMonitorRepositoryProvider).allowShiftClose(
            openingEntry: widget.openingEntry,
            reason: _reasonController.text.trim(),
          );
      if (!mounted) return;
      ref.invalidate(shiftMonitorDataProvider);
      Navigator.of(context).pop(
        preview.userFullName.isNotEmpty ? preview.userFullName : preview.user,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = _errorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final preview = _preview;

    return AlertDialog(
      title: Text(
        preview == null
            ? l10n.shiftMonitorAllowCloseAction
            : l10n.shiftMonitorAllowCloseTitle(preview.userFullName),
      ),
      content: SizedBox(
        width: ResponsiveUtils.getDialogWidth(
          context,
          small: 320,
          medium: 420,
          large: 480,
        ),
        child: _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: preview == null
                    ? Text(_error ?? '')
                    : _buildBody(context, preview),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        // Nothing to allow: no confirm button at all.
        if (_blocked)
          FilledButton(
            key: const Key('allowCloseConfirm'),
            onPressed: (_submitting || _loading) ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.shiftMonitorAllowCloseConfirm),
          ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, ForceClosePreview preview) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final blockers = preview.closeBlockers;
    final allowed = blockers.allowed;

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!allowed.isEmpty) ...[
            Text(
              l10n.shiftMonitorAllowCloseExisting(
                allowed.byLabel,
                allowed.at == null
                    ? l10n.commonNotSpecified
                    : formatDateTime(context, allowed.at!),
              ),
              key: const Key('allowCloseExisting'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (!_blocked)
            Text(
              l10n.shiftMonitorAllowCloseNothing,
              key: const Key('allowCloseNothing'),
              style: theme.textTheme.bodyMedium,
            )
          else ...[
            Text(
              l10n.shiftMonitorAllowCloseIntro(
                preview.userFullName,
                preview.posProfile,
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _buildOpenItems(context, blockers),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('allowCloseReason'),
              controller: _reasonController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10n.shiftMonitorForceCloseReasonLabel,
                hintText: l10n.shiftMonitorAllowCloseReasonHint,
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if ((value ?? '').trim().length < minReasonLength) {
                  return l10n.shiftMonitorAllowCloseReasonTooShort;
                }
                return null;
              },
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              key: const Key('allowCloseError'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }

  /// The items this allowance will cover, grouped by kind.
  Widget _buildOpenItems(BuildContext context, ShiftCloseBlockers blockers) {
    final theme = Theme.of(context);
    final onColor = theme.colorScheme.onSecondaryContainer;
    final style = theme.textTheme.bodySmall?.copyWith(color: onColor);
    const maxItems = 3;

    return Card(
      key: const Key('allowCloseItemsCard'),
      margin: EdgeInsets.zero,
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.shiftMonitorAllowCloseItems(blockers.total),
              style: style?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final category in blockers.openCategories)
              _buildCategory(context, category, maxItems, style),
          ],
        ),
      ),
    );
  }

  Widget _buildCategory(
    BuildContext context,
    ShiftCloseBlockerCategory category,
    int maxItems,
    TextStyle? style,
  ) {
    final count = category.count > 0 ? category.count : category.items.length;
    final shown = category.items.take(maxItems).toList();
    final hidden = count - shown.length;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${shiftCloseBlockerTitle(context, category.key)} (${formatCount(context, count)})',
            style: style?.copyWith(fontWeight: FontWeight.w600),
          ),
          for (final item in shown)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, top: 2),
              child: Text(shiftCloseBlockerItemLine(context, item), style: style),
            ),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, top: 2),
              child: Text(context.l10n.shiftCloseBlockerMore(hidden), style: style),
            ),
        ],
      ),
    );
  }
}
