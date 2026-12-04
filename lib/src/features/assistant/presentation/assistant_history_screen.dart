import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/localization/localization_extensions.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/localization/user_error_message.dart';
import '../data/assistant_models.dart';
import '../data/assistant_repository.dart';
import 'widgets/assistant_kind_ui.dart';

/// Where the history page is registered (a sibling of `/assistant`, so
/// opening it never builds a second assistant screen under it).
const assistantHistoryRoute = '/assistant-history';

/// The user's conversations. Tapping one pops this page with the thread id;
/// the assistant screen below opens it.
class AssistantHistoryScreen extends ConsumerStatefulWidget {
  const AssistantHistoryScreen({super.key});

  @override
  ConsumerState<AssistantHistoryScreen> createState() =>
      _AssistantHistoryScreenState();
}

class _AssistantHistoryScreenState
    extends ConsumerState<AssistantHistoryScreen> {
  static const _pageSize = 30;

  final TextEditingController _search = TextEditingController();
  final List<AssistantThreadSummary> _rows = [];
  Timer? _debounce;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _error;
  int _serial = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final serial = ++_serial;
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = _rows.isEmpty;
      }
      _error = null;
    });
    try {
      final page = await ref
          .read(assistantRepositoryProvider)
          .threads(
            limit: _pageSize,
            start: more ? _rows.length : 0,
            search: _search.text,
          );
      if (!mounted || serial != _serial) return;
      setState(() {
        if (!more) _rows.clear();
        // A page can overlap the rows already shown (new activity shifts it).
        final seen = {for (final r in _rows) r.thread};
        _rows.addAll([
          for (final t in page.threads)
            if (seen.add(t.thread)) t,
        ]);
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || serial != _serial) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  String _when(BuildContext context, String? raw) {
    final at = raw == null
        ? null
        : DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (at == null) return '';
    final now = DateTime.now();
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final locale = Localizations.localeOf(context).toString();
    final diff = today.difference(day).inDays;
    if (diff == 0) return DateFormat.Hm(locale).format(at);
    if (diff == 1) return context.l10n.assistantYesterday;
    if (diff < 7) return DateFormat.E(locale).format(at);
    return DateFormat.MMMd(locale).format(at);
  }

  IconData _statusIcon(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'confirmed':
        return Icons.check_circle_outline;
      case 'discarded':
        return Icons.block;
      case 'failed':
        return Icons.error_outline;
      case 'draft':
        return Icons.edit_note;
      default:
        return Icons.chat_bubble_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.assistantHistoryTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              key: const ValueKey('history-search'),
              controller: _search,
              onChanged: _onSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                prefixIcon: const Icon(Icons.search),
                hintText: l10n.assistantHistorySearchHint,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(child: _body(context, l10n, theme)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n, ThemeData theme) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${l10n.assistantHistoryLoadFailed}\n'
                '${context.userErrorMessage(_error)}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: _load,
                child: Text(l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: _rows.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    l10n.assistantHistoryEmpty,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: _rows.length + (_hasMore ? 1 : 0),
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                if (i == _rows.length) {
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      child: _loadingMore
                          ? const CircularProgressIndicator()
                          : TextButton(
                              key: const ValueKey('history-load-more'),
                              onPressed: () => _load(more: true),
                              child: Text(l10n.assistantHistoryLoadMore),
                            ),
                    ),
                  );
                }
                final row = _rows[i];
                final title = row.title.isNotEmpty
                    ? row.title
                    : assistantKindLabel(l10n, row.lastKind ?? '');
                return ListTile(
                  key: ValueKey('thread-${row.thread}'),
                  leading: Icon(_statusIcon(row.lastStatus)),
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: row.preview.isEmpty
                      ? null
                      : Text(
                          row.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _when(context, row.lastAt),
                        style: theme.textTheme.labelSmall,
                      ),
                      if (row.count > 1)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${row.count}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                  onTap: () => Navigator.of(context).pop(row.thread),
                );
              },
            ),
    );
  }
}
