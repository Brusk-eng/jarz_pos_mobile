import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/models/factory_fulfilment_config.dart';
import '../../data/repositories/pos_repository.dart';
import '../../state/factory_fulfilment_providers.dart';
import '../../state/pos_notifier.dart';
import '../../../factory_desk/state/desk_till_providers.dart';

/// Opens the "Factory store" setting: which warehouse B2B Supply orders
/// shipped from the factory draw their stock from. Managers only (the side
/// menu offers it on the server's `can_configure`).
Future<void> showFactoryStoreDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const FactoryStoreDialog(),
  );
}

class FactoryStoreDialog extends ConsumerStatefulWidget {
  const FactoryStoreDialog({super.key});

  @override
  ConsumerState<FactoryStoreDialog> createState() => _FactoryStoreDialogState();
}

class _FactoryStoreDialogState extends ConsumerState<FactoryStoreDialog> {
  String? _picked;
  bool _saving = false;
  String? _error;
  bool _deskSaving = false;
  String? _deskError;

  /// Turns the Factory Desk on or off after a confirm. A refusal (for
  /// instance undispatched desk orders while turning it off) is the server's
  /// own sentence, shown under the switch.
  Future<void> _setDeskEnabled(bool enabled) async {
    final l10n = context.l10n;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.factoryDeskSwitchTitle),
            content: Text(
              enabled
                  ? l10n.factoryDeskEnableConfirm
                  : l10n.factoryDeskDisableConfirm,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                key: const ValueKey('factory-desk-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.commonConfirm),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() {
      _deskSaving = true;
      _deskError = null;
    });
    try {
      await ref.read(posRepositoryProvider).setFactoryDeskEnabled(enabled);
      if (!mounted) return;
      ref.invalidate(factoryFulfilmentConfigProvider);
      ref.invalidate(deskTillStatusProvider);
      // The POS reads the same config: "Book from factory", and the branch
      // "Ship from factory" switch the desk retires.
      await ref.read(posNotifierProvider.notifier).loadFactoryFulfilmentConfig();
      if (!mounted) return;
      setState(() => _deskSaving = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            enabled ? l10n.factoryDeskEnabled : l10n.factoryDeskDisabled,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final text = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _deskSaving = false;
        _deskError = text.isEmpty ? l10n.factoryDeskSaveFailed : text;
      });
    }
  }

  Widget _buildDeskSwitch(FactoryFulfilmentConfig config) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        SwitchListTile.adaptive(
          key: const ValueKey('factory-desk-switch'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.factory_outlined),
          value: config.deskEnabled,
          onChanged: (_saving || _deskSaving)
              ? null
              : (value) => _setDeskEnabled(value),
          title: Text(
            l10n.factoryDeskSwitchTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            config.deskEnabled
                ? l10n.factoryDeskSwitchOnHint(
                    config.deskProfile ?? l10n.factoryDeskBadge,
                  )
                : l10n.factoryDeskSwitchOffHint,
          ),
        ),
        if (_deskSaving) const LinearProgressIndicator(),
        if (_deskError != null) ...[
          const SizedBox(height: 4),
          Text(
            _deskError!,
            key: const ValueKey('factory-desk-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }

  Future<void> _save(FactoryFulfilmentConfig config) async {
    final l10n = context.l10n;
    final picked = _picked;
    if (picked == null || picked == config.warehouse) return;
    final label = config.warehouseOptions
        .firstWhere(
          (option) => option.name == picked,
          orElse: () => FactoryWarehouseOption(name: picked, warehouseName: ''),
        )
        .label;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.factoryStoreTitle),
            content: Text(l10n.factoryStoreConfirm(label)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                key: const ValueKey('factory-store-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.commonConfirm),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(posRepositoryProvider).setFactoryFulfilmentWarehouse(picked);
      if (!mounted) return;
      ref.invalidate(factoryFulfilmentConfigProvider);
      // The POS reads the same config for its "Ship from factory" switch.
      final pos = ref.read(posNotifierProvider.notifier);
      await pos.loadFactoryFulfilmentConfig();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.factoryStoreSaved(label))),
      );
    } catch (e) {
      if (!mounted) return;
      // The server's own sentence (e.g. undispatched factory orders still use
      // the old store), shown as-is: it is the only useful explanation.
      final text = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _saving = false;
        _error = text.isEmpty ? l10n.factoryStoreSaveFailed : text;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final configAsync = ref.watch(factoryFulfilmentConfigProvider);
    final config = configAsync.valueOrNull;

    final Widget body;
    if (config == null) {
      body = const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else {
      final picked = _picked ?? config.warehouse;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.factoryStoreDescription),
          const SizedBox(height: 12),
          Text(
            l10n.factoryStoreCurrent(
              config.warehouseLabel ?? l10n.factoryStoreNotSet,
            ),
            key: const ValueKey('factory-store-current'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (config.warehouseOptions.isEmpty)
            Text(l10n.factoryStoreNoOptions)
          else
            for (final option in config.warehouseOptions)
              ListTile(
                key: ValueKey('factory-store-option-${option.name}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                enabled: !_saving,
                leading: Icon(
                  option.name == picked
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: option.name == picked
                      ? theme.colorScheme.primary
                      : null,
                ),
                title: Text(option.label),
                subtitle: option.label == option.name
                    ? null
                    : Text(option.name),
                onTap: () => setState(() {
                  _picked = option.name;
                  _error = null;
                }),
              ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              key: const ValueKey('factory-store-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          // A server that predates the desk sends no desk keys: no switch.
          if (config.deskSupported && config.canConfigure)
            _buildDeskSwitch(config),
        ],
      );
    }

    final canSave =
        config != null &&
        !_saving &&
        _picked != null &&
        _picked != config.warehouse;
    return AlertDialog(
      title: Text(l10n.factoryStoreTitle),
      content: SingleChildScrollView(child: body),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('factory-store-save'),
          onPressed: canSave ? () => _save(config) : null,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.commonSave),
        ),
      ],
    );
  }
}
