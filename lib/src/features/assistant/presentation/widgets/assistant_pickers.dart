import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../purchase/data/purchase_service.dart';
import '../../data/assistant_repository.dart';
import 'assistant_card_parts.dart';

/// A picked supplier or item: the code the server needs and the name shown.
class AssistantPick {
  const AssistantPick({
    required this.code,
    required this.name,
    this.uom,
    this.uoms = const [],
    this.bomName,
    this.rate,
    this.isNewSupplier = false,
  });

  /// Suppliers only: the "Add «name» as a new supplier" row was chosen
  /// ([name] is the name to create; [code] is empty).
  final bool isNewSupplier;

  /// Phone orders: the selling price on the branch's list.
  final double? rate;

  final String code;
  final String name;

  /// Items only: the stock unit, when the search row carries it.
  final String? uom;

  /// Items only: every unit the item can be used in (stock unit first).
  final List<String> uoms;

  /// Production only: the item's active default recipe.
  final String? bomName;
}

/// Supplier search over `jarz_pos.api.purchase.get_suppliers`.
Future<AssistantPick?> showAssistantSupplierPicker(
  BuildContext context, {
  String? initialQuery,
  String? newSupplierName,
}) {
  return showDialog<AssistantPick>(
    context: context,
    builder: (_) => _AssistantSearchDialog(
      initialQuery: initialQuery,
      newSupplierName: newSupplierName,
      supplierMode: true,
    ),
  );
}

/// Item search over `jarz_pos.api.assistant.search_items`, scoped to the
/// card's [kind] (G2): production lists only items with a recipe, counts and
/// transfers stock items, purchases purchasable items.
Future<AssistantPick?> showAssistantItemPicker(
  BuildContext context, {
  required String kind,
  String? initialQuery,
  String? posProfile,
}) {
  return showDialog<AssistantPick>(
    context: context,
    builder: (_) => _AssistantSearchDialog(
      initialQuery: initialQuery,
      supplierMode: false,
      kind: kind,
      posProfile: posProfile,
    ),
  );
}

class _AssistantSearchDialog extends ConsumerStatefulWidget {
  const _AssistantSearchDialog({
    required this.supplierMode,
    this.kind,
    this.initialQuery,
    this.posProfile,
    this.newSupplierName,
  });

  final String? newSupplierName;
  final String? posProfile;
  final bool supplierMode;
  final String? kind;
  final String? initialQuery;

  @override
  ConsumerState<_AssistantSearchDialog> createState() =>
      _AssistantSearchDialogState();
}

class _AssistantSearchDialogState
    extends ConsumerState<_AssistantSearchDialog> {
  late final TextEditingController _controller;
  Timer? _debounce;
  int _token = 0;
  bool _loading = false;
  List<AssistantPick> _results = const [];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _search(_controller.text),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(value));
  }

  Future<void> _search(String query) async {
    final token = ++_token;
    setState(() => _loading = true);
    try {
      final List<AssistantPick> picks;
      if (widget.supplierMode) {
        final rows = await ref
            .read(purchaseServiceProvider)
            .getSuppliers(query.trim());
        picks = [for (final row in rows) ?_toPick(row)];
      } else {
        final hits = await ref
            .read(assistantRepositoryProvider)
            .searchItems(
              query: query,
              kind: widget.kind,
              posProfile: widget.posProfile,
            );
        picks = [
          for (final hit in hits)
            AssistantPick(
              code: hit.itemCode,
              name: hit.itemName,
              uom: hit.stockUom,
              uoms: [
                if (hit.stockUom != null) hit.stockUom!,
                for (final u in hit.uoms)
                  if (u != hit.stockUom) u,
              ],
              bomName: hit.bomName,
              rate: hit.rate,
            ),
        ];
      }
      if (!mounted || token != _token) return;
      setState(() {
        _results = picks;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _results = const [];
        _loading = false;
      });
    }
  }

  AssistantPick? _toPick(Map<String, dynamic> row) {
    final code = (row['name'] ?? '').toString().trim();
    if (code.isEmpty) return null;
    final name = (row['supplier_name'] ?? code).toString().trim();
    return AssistantPick(code: code, name: name.isEmpty ? code : name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final supplier = widget.supplierMode;
    return AlertDialog(
      title: Text(
        supplier ? l10n.assistantSupplierPick : l10n.assistantPickItem,
      ),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: supplier
                    ? l10n.commonSearchSuppliers
                    : l10n.commonSearchItems,
              ),
              onChanged: _onChanged,
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (supplier &&
                (widget.newSupplierName?.trim().isNotEmpty ?? false))
              ListTile(
                key: const ValueKey('pick-new-supplier'),
                dense: true,
                leading: const Icon(Icons.add_business_outlined),
                title: Text(
                  assistantText(
                    context,
                    'Add «${widget.newSupplierName!.trim()}» as a new supplier',
                    'إضافة «${widget.newSupplierName!.trim()}» كمورد جديد',
                  ),
                ),
                onTap: () => Navigator.of(context).pop(
                  AssistantPick(
                    code: '',
                    name: widget.newSupplierName!.trim(),
                    isNewSupplier: true,
                  ),
                ),
              ),
            Expanded(
              child: !_loading && _results.isEmpty
                  ? Center(
                      child: Text(
                        supplier ? l10n.commonNoSuppliers : l10n.commonNoItems,
                      ),
                    )
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final pick = _results[index];
                        return ListTile(
                          dense: true,
                          title: Text(pick.name),
                          subtitle: pick.name == pick.code
                              ? null
                              : Text(
                                  pick.code,
                                  textDirection: TextDirection.ltr,
                                ),
                          onTap: () => Navigator.of(context).pop(pick),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
      ],
    );
  }
}

/// The units [itemCode] can be used in (stock unit first), read once from
/// `jarz_pos.api.purchase.get_item_details`; empty on any failure (the card
/// then falls back to the line's own unit).
Future<List<String>> loadAssistantItemUoms(
  PurchaseService service,
  String itemCode,
) async {
  try {
    final detail = await service.getItemDetails(itemCode);
    final units = <String>[];
    final stock = (detail['stock_uom'] ?? '').toString().trim();
    if (stock.isNotEmpty) units.add(stock);
    final rows = detail['uoms'];
    if (rows is List) {
      for (final row in rows) {
        if (row is Map) {
          final uom = (row['uom'] ?? '').toString().trim();
          if (uom.isNotEmpty && !units.contains(uom)) units.add(uom);
        }
      }
    }
    return units;
  } catch (_) {
    return const [];
  }
}
