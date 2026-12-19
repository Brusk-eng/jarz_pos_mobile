// Tap on an order number in a chat message: look it up and show the order.
//
// The app has no stand-alone order-details screen (orders live on the
// Kanban board), so this shows the answer of `resolve_order_ref` in a sheet
// with "Open board" / "Copy". A warning chip says when the order belongs to
// another customer than the one in this chat.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../kanban/providers/kanban_provider.dart';
import '../../data/chat_repository.dart';
import '../../data/models/chat_order_ref_models.dart';
import '../chat_labels.dart';

/// The conversation a message belongs to, for the widgets below it (a
/// tapped order number is resolved against that chat's customer).
class ChatConversationScope extends InheritedWidget {
  const ChatConversationScope({
    super.key,
    required this.conversation,
    required super.child,
  });

  final String conversation;

  static String? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ChatConversationScope>()
      ?.conversation;

  @override
  bool updateShouldNotify(ChatConversationScope oldWidget) =>
      oldWidget.conversation != conversation;
}

/// A readable line for a failed backend call: the server's own message
/// (Frappe `_server_messages` / `message` / `exception`) in any UI language,
/// never a bare "Dio error".
String chatBackendErrorText(Object error) {
  String? fromData(dynamic data) {
    if (data is Map) {
      final raw = data['_server_messages'];
      if (raw is String && raw.isNotEmpty) {
        try {
          final parts = <String>[];
          for (final item in jsonDecode(raw) as List) {
            final decoded = item is String ? jsonDecode(item) : item;
            final text = decoded is Map ? decoded['message'] : decoded;
            if (text is String && text.trim().isNotEmpty) parts.add(text);
          }
          final cleaned = parts
              .join(' ')
              .replaceAll(RegExp(r'<[^>]*>'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (cleaned.isNotEmpty) return cleaned;
        } catch (_) {}
      }
      final exc = data['exception'];
      if (exc is String && exc.isNotEmpty) {
        final i = exc.lastIndexOf(': ');
        return (i >= 0 ? exc.substring(i + 2) : exc).trim();
      }
      final msg = data['message'];
      if (msg is String && msg.isNotEmpty) return msg;
    }
    return null;
  }

  if (error is DioException) {
    final text = fromData(error.response?.data);
    if (text != null) return text;
    final code = error.response?.statusCode;
    if (code != null) return 'Server error ($code)';
    return error.message ?? 'Network error';
  }
  final t = error.toString();
  return t.startsWith('Exception: ') ? t.substring(11) : t;
}

/// Looks [ref] up (digits or an invoice name) and opens the order sheet; a
/// SnackBar says so when there is no such order.
Future<void> openChatOrderRef(BuildContext context, String ref) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final repo = ProviderScope.containerOf(context, listen: false)
      .read(chatRepositoryProvider);
  final conversation = ChatConversationScope.maybeOf(context) ?? '';
  final number = ref.replaceFirst('#', '');
  final notFound =
      chatBi(context, 'No order #$number found', 'مفيش أوردر رقم $number');
  ChatResolvedOrder order;
  try {
    order = await repo.resolveOrderRef(number, conversation: conversation);
  } catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(chatBackendErrorText(e))));
    return;
  }
  if (!order.found) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const ValueKey('chat-order-not-found'),
        content: Text(notFound),
      ));
    return;
  }
  if (!context.mounted) return;
  await showChatOrderSheet(context, order);
}

/// Points the Kanban board at [order]: its search box gets the order number
/// (the board matches the WooCommerce number exactly, and invoice names by
/// LIKE, so the invoice name is the fallback) and its branch is added to the
/// selected branches when the board is filtered to others.
void chatShowOrderOnBoard(ProviderContainer container, ChatResolvedOrder order) {
  final term = order.orderNumber ?? order.salesInvoice ?? '';
  if (term.isEmpty) return;
  final notifier = container.read(kanbanProvider.notifier);
  final state = container.read(kanbanProvider);
  final branch = order.posProfile;
  if (branch != null &&
      state.selectedBranches.isNotEmpty &&
      !state.selectedBranches.contains(branch)) {
    notifier.setSelectedBranches({...state.selectedBranches, branch});
  }
  notifier.updateFilters(state.filters.copyWith(searchTerm: term));
}

Future<void> showChatOrderSheet(
  BuildContext context,
  ChatResolvedOrder order,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => ChatOrderSheet(
      order: order,
      onOpenBoard: () {
        Navigator.of(sheetContext).pop();
        chatShowOrderOnBoard(
          ProviderScope.containerOf(context, listen: false),
          order,
        );
        GoRouter.maybeOf(context)?.go('/kanban');
      },
    ),
  );
}

class ChatOrderSheet extends StatelessWidget {
  const ChatOrderSheet({super.key, required this.order, this.onOpenBoard});

  final ChatResolvedOrder order;
  final VoidCallback? onOpenBoard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <MapEntry<String, String>>[
      if (order.customerName != null || order.customer != null)
        MapEntry(chatBi(context, 'Customer', 'العميل'),
            order.customerName ?? order.customer!),
      if (order.postingDate != null)
        MapEntry(chatBi(context, 'Date', 'التاريخ'), order.postingDate!),
      if (order.state != null)
        MapEntry(chatBi(context, 'State', 'الحالة'), order.state!),
      if (order.posProfile != null)
        MapEntry(chatBi(context, 'Branch', 'الفرع'), order.posProfile!),
      if (order.salesInvoice != null)
        MapEntry(chatBi(context, 'Invoice', 'الفاتورة'), order.salesInvoice!),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          key: const ValueKey('chat-order-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              chatBi(context, 'Order #${order.displayNumber}',
                  'أوردر رقم ${order.displayNumber}'),
              style: theme.textTheme.titleLarge,
            ),
            if (!order.belongsToChatCustomer)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Chip(
                  key: const ValueKey('chat-order-other-customer'),
                  avatar: Icon(Icons.warning_amber_rounded,
                      color: theme.colorScheme.error),
                  label: Text(chatBi(
                    context,
                    'Not this customer\'s order',
                    'الأوردر ده مش بتاع العميل ده',
                  )),
                ),
              ),
            const SizedBox(height: 8),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(r.key, style: theme.textTheme.labelMedium),
                    ),
                    Expanded(child: Text(r.value)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (onOpenBoard != null)
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('chat-order-open-board'),
                      onPressed: onOpenBoard,
                      icon: const Icon(Icons.open_in_new),
                      label: Text(chatBi(context, 'Open order', 'افتح الأوردر')),
                    ),
                  ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const ValueKey('chat-order-copy'),
                  onPressed: () => Clipboard.setData(ClipboardData(
                      text: order.salesInvoice ?? order.displayNumber)),
                  icon: const Icon(Icons.copy_outlined),
                  label: Text(chatBi(context, 'Copy', 'نسخ')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
