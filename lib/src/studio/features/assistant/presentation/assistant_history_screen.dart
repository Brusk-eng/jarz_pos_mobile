import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../data/assistant_models.dart';
import '../data/assistant_repository.dart';
import 'assistant_strings.dart';
import 'widgets/assistant_mode_sheet.dart';

/// Past conversations, newest first, with search and "show more". Tapping one
/// pops this page with its thread id; the assistant screen opens it.
class StudioAssistantHistoryScreen extends ConsumerStatefulWidget {
  const StudioAssistantHistoryScreen({super.key});

  @override
  ConsumerState<StudioAssistantHistoryScreen> createState() =>
      _StudioAssistantHistoryScreenState();
}

class _StudioAssistantHistoryScreenState
    extends ConsumerState<StudioAssistantHistoryScreen> {
  static const _page = 30;
  final List<AssistantThreadSummary> _rows = [];
  bool _loading = true;
  bool _more = false;
  Object? _error;
  String _search = '';
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _rows.clear();
    });
    try {
      final p = await ref
          .read(studioAssistantRepositoryProvider)
          .threads(
            limit: _page,
            start: reset ? 0 : _rows.length,
            search: _search,
          );
      if (!mounted || seq != _seq) return;
      setState(() {
        final seen = {for (final r in _rows) r.thread};
        _rows.addAll([
          for (final t in p.threads)
            if (seen.add(t.thread)) t,
        ]);
        _more = p.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String _when(BuildContext context, String? iso) {
    final d = DateTime.tryParse((iso ?? '').replaceFirst(' ', 'T'));
    if (d == null) return '';
    final s = StudioAssistantStrings.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final hm =
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (day == today) return hm;
    if (day == today.subtract(const Duration(days: 1))) {
      return '${s.studioAssistantYesterday} $hm';
    }
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          key: const ValueKey('back'),
          onPressed: () => context.pop(),
        ),
        title: Text(s.studioAssistantHistoryTitle),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                key: const ValueKey('history-search'),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: s.studioAssistantHistorySearchHint,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), () {
                    _search = v;
                    _load(reset: true);
                  });
                },
              ),
            ),
            Expanded(
              child: _rows.isEmpty && _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _rows.isEmpty && _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.studioAssistantHistoryLoadFailed),
                          TextButton(
                            onPressed: () => _load(reset: true),
                            child: Text(s.studioAssistantRetry),
                          ),
                        ],
                      ),
                    )
                  : _rows.isEmpty
                  ? Center(
                      key: const ValueKey('history-empty'),
                      child: Text(s.studioAssistantHistoryEmpty),
                    )
                  : ListView(
                      key: const ValueKey('history-list'),
                      children: [
                        for (final t in _rows)
                          ListTile(
                            key: ValueKey('thread-${t.thread}'),
                            leading: Icon(
                              studioAssistantKindIcon(t.lastKind),
                              color: StudioColors.deepPlum,
                            ),
                            title: Text(
                              (t.title ?? t.preview ?? t.thread),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                _when(context, t.lastAt),
                                s.studioAssistantTurnCount(t.count),
                                if ((t.lastKind ?? '').isNotEmpty)
                                  s.kindLabel(t.lastKind!),
                              ].where((x) => x.isNotEmpty).join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                            onTap: () => context.pop(t.thread),
                          ),
                        if (_more)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: TextButton(
                              key: const ValueKey('history-more'),
                              onPressed: _loading
                                  ? null
                                  : () => _load(reset: false),
                              child: Text(s.studioAssistantHistoryLoadMore),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
