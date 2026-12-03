import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../purchase/data/purchase_service.dart';

/// A picked supplier or item: the code the server needs and the name shown.
class AssistantPick {
  const AssistantPick({required this.code, required this.name, this.uom});

  final String code;
  final String name;

  /// Items only: the stock unit, when the search row carries it.
  final String? uom;
}

/// Supplier search over `jarz_pos.api.purchase.get_suppliers`.
Future<AssistantPick?> showAssistantSupplierPicker(
  BuildContext context, {
  String? initialQuery,
}) {
  return showDialog<AssistantPick>(
    context: context,
    builder: (_) => _AssistantSearchDialog(
      initialQuery: initialQuery,
      supplierMode: true,
    ),
  );
}

/// Item search over `jarz_pos.api.purchase.search_items`.
Future<AssistantPick?> showAssistantItemPicker(
  BuildContext context, {
  String? initialQuery,
}) {
  return showDialog<AssistantPick>(
    context: context,
    builder: (_) => _AssistantSearchDialog(
      initialQuery: initialQuery,
      supplierMode: false,
    ),
  );
}

class _AssistantSearchDialog extends ConsumerStatefulWidget {
  const _AssistantSearchDialog({
    required this.supplierMode,
    this.initialQuery,
  });

  final bool supplierMode;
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _search(_controller.text));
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
      final service = ref.read(purchaseServiceProvider);
      final rows = widget.supplierMode
          ? await service.getSuppliers(query.trim())
          : await service.searchItems(query.trim());
      if (!mounted || token != _token) return;
      setState(() {
        _results = [
          for (final row in rows) ?_toPick(row),
        ];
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
    if (widget.supplierMode) {
      final code = (row['name'] ?? '').toString().trim();
      if (code.isEmpty) return null;
      final name = (row['supplier_name'] ?? code).toString().trim();
      return AssistantPick(code: code, name: name.isEmpty ? code : name);
    }
    final code = (row['item_code'] ?? row['name'] ?? '').toString().trim();
    if (code.isEmpty) return null;
    final name = (row['item_name'] ?? code).toString().trim();
    final uom = (row['stock_uom'] ?? '').toString().trim();
    return AssistantPick(
      code: code,
      name: name.isEmpty ? code : name,
      uom: uom.isEmpty ? null : uom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final supplier = widget.supplierMode;
    return AlertDialog(
      title: Text(supplier ? l10n.assistantSupplierPick : l10n.assistantPickItem),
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
                hintText:
                    supplier ? l10n.commonSearchSuppliers : l10n.commonSearchItems,
              ),
              onChanged: _onChanged,
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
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
