import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import '../../data/assistant_repository.dart';

/// `jarz_pos.api.assistant.search_refs` kinds (Release 2).
abstract final class AssistantRefKind {
  static const recurring = 'recurring';
  static const employee = 'employee';
  static const party = 'party';
  static const user = 'user';
  static const invoice = 'invoice';
  static const label = 'label';
  static const shiftType = 'shift_type';

  /// Version 3: the customer of a phone order.
  static const customer = 'customer';

  /// Version 7: an existing task of the board.
  static const task = 'task';
}

/// Searches one reference [kind] (an expense, an employee, a lead...) and
/// returns the row the user taps. [initialQuery] is what the model heard.
Future<AssistantRefHit?> showAssistantRefPicker(
  BuildContext context, {
  required String kind,
  required String title,
  String? initialQuery,
}) {
  return showDialog<AssistantRefHit>(
    context: context,
    builder: (_) => _AssistantRefDialog(
      kind: kind,
      title: title,
      initialQuery: initialQuery,
    ),
  );
}

class _AssistantRefDialog extends ConsumerStatefulWidget {
  const _AssistantRefDialog({
    required this.kind,
    required this.title,
    this.initialQuery,
  });

  final String kind;
  final String title;
  final String? initialQuery;

  @override
  ConsumerState<_AssistantRefDialog> createState() =>
      _AssistantRefDialogState();
}

class _AssistantRefDialogState extends ConsumerState<_AssistantRefDialog> {
  late final TextEditingController _controller;
  Timer? _debounce;
  int _token = 0;
  bool _loading = false;
  List<AssistantRefHit> _results = const [];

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
      final hits = await ref
          .read(assistantRepositoryProvider)
          .searchRefs(kind: widget.kind, query: query);
      if (!mounted || token != _token) return;
      setState(() {
        _results = hits;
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('ref-search'),
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: l10n.assistantRefSearchHint,
              ),
              onChanged: _onChanged,
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: !_loading && _results.isEmpty
                  ? Center(child: Text(l10n.assistantRefNothingFound))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final hit = _results[index];
                        return ListTile(
                          dense: true,
                          title: Text(hit.label),
                          subtitle: hit.sub == null ? null : Text(hit.sub!),
                          onTap: () => Navigator.of(context).pop(hit),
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
