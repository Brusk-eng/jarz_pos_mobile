// "Add as payment receipt": turns a customer's photo into the payment receipt
// of one of their orders without leaving the chat.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/chat_repository.dart';
import '../../data/models/chat_models.dart';
import '../../data/models/chat_order_ref_models.dart';
import '../chat_labels.dart';
import '../chat_linkify.dart' show chatNormalizeDigits;
import 'chat_order_ref_sheet.dart';

/// Receipt API spellings (as the Kanban transfer-proof step sends them).
const chatReceiptMethods = <String>['InstaPay', 'Wallet'];

/// Whether [message] is a customer photo that can become a receipt.
bool chatCanAddReceipt(ChatMessage message) =>
    message.isInbound &&
    message.name.isNotEmpty &&
    !message.isDeleted &&
    message.messageType == 'image' &&
    ChatRepository.isSessionMediaUrl(message.mediaUrl);

/// The newest order without a receipt that is not cancelled, else null.
ChatReceiptTarget? chatPreselectReceiptTarget(List<ChatReceiptTarget> rows) {
  for (final t in rows) {
    if (!t.hasReceipt && t.docstatus != 2) return t;
  }
  return null;
}

/// Opens the sheet; on success shows a SnackBar with the order number.
Future<ChatAttachedReceipt?> showChatReceiptSheet(
  BuildContext context, {
  required String conversation,
  required ChatMessage message,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showModalBottomSheet<(ChatAttachedReceipt, String)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ChatReceiptSheet(
      conversation: conversation,
      message: message.name,
    ),
  );
  if (result == null) return null;
  final (receipt, number) = result;
  final en = 'Receipt added to order #$number';
  final ar = 'تمت إضافة الإيصال للأوردر رقم $number';
  final isAr = context.mounted &&
      Localizations.localeOf(context).languageCode == 'ar';
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      key: const ValueKey('chat-receipt-added-snack'),
      content: Text(isAr ? ar : en),
    ));
  return receipt;
}

class ChatReceiptSheet extends ConsumerStatefulWidget {
  const ChatReceiptSheet({
    super.key,
    required this.conversation,
    required this.message,
  });

  final String conversation;

  /// The `Jarz Chat Message` name of the photo.
  final String message;

  @override
  ConsumerState<ChatReceiptSheet> createState() => _ChatReceiptSheetState();
}

class _ChatReceiptSheetState extends ConsumerState<ChatReceiptSheet> {
  final _manual = TextEditingController();
  final _amount = TextEditingController();
  List<ChatReceiptTarget> _targets = const [];
  bool _loading = true;
  String? _loadError;
  String? _selected;
  String? _selectedNumber;
  String _method = chatReceiptMethods.first;
  bool _busy = false;
  String? _error;
  String? _manualMessage;

  ChatRepository get _repo => ref.read(chatRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _manual.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.fetchReceiptTargets(widget.conversation);
      if (!mounted) return;
      final pick = chatPreselectReceiptTarget(rows);
      setState(() {
        _targets = rows;
        _loading = false;
        _selected = pick?.salesInvoice;
        _selectedNumber = pick?.displayNumber;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = chatBackendErrorText(e);
      });
    }
  }

  Future<void> _findManual() async {
    final ref = chatNormalizeDigits(_manual.text).replaceAll('#', '').trim();
    if (ref.isEmpty) return;
    setState(() => _manualMessage = null);
    try {
      final o = await _repo.resolveOrderRef(
        ref,
        conversation: widget.conversation,
      );
      if (!mounted) return;
      if (!o.found || o.salesInvoice == null) {
        setState(() => _manualMessage = chatBi(
              context,
              'No order #$ref found',
              'مفيش أوردر رقم $ref',
            ));
        return;
      }
      setState(() {
        _selected = o.salesInvoice;
        _selectedNumber = o.displayNumber;
        _manualMessage = o.belongsToChatCustomer
            ? null
            : chatBi(
                context,
                'Careful: this order belongs to another customer',
                'انتبه: الأوردر ده بتاع عميل تاني',
              );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _manualMessage = chatBackendErrorText(e));
    }
  }

  Future<void> _confirm() async {
    final invoice = _selected;
    if (invoice == null || _busy) return;
    final amountText = chatNormalizeDigits(_amount.text).trim();
    double? amount;
    if (amountText.isNotEmpty) {
      amount = double.tryParse(amountText.replaceAll(',', '.'));
      if (amount == null || amount <= 0) {
        setState(() => _error = chatBi(
              context,
              'Enter a valid amount, or leave it blank for the order total',
              'اكتب مبلغ صحيح، أو سيبه فاضي لإجمالي الأوردر',
            ));
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await _repo.attachReceiptFromChat(
        message: widget.message,
        salesInvoice: invoice,
        paymentMethod: _method,
        amount: amount,
      );
      if (!mounted) return;
      Navigator.of(context).pop((r, _selectedNumber ?? invoice));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = chatBackendErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('chat-receipt-sheet'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              chatBi(context, 'Add as payment receipt',
                  'إضافة كإيصال دفع'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Text(chatBi(context, 'Order', 'الأوردر'),
                style: theme.textTheme.labelLarge),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_loadError != null)
              Text(_loadError!, style: TextStyle(color: theme.colorScheme.error))
            else if (_targets.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(chatBi(context, 'No recent orders for this customer',
                    'مفيش أوردرات حديثة للعميل ده')),
              )
            else
              for (final t in _targets)
                ListTile(
                  key: ValueKey('chat-receipt-target-${t.salesInvoice}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  selected: _selected == t.salesInvoice,
                  title: Text('#${t.displayNumber}'
                      '${t.postingDate != null ? '  ·  ${t.postingDate}' : ''}'),
                  subtitle: Text([
                    if (t.state != null) t.state!,
                    if (t.paymentMethod != null) t.paymentMethod!,
                    if (t.hasReceipt)
                      chatBi(context, 'has receipt', 'عليه إيصال') +
                          (t.receiptStatus != null
                              ? ' (${t.receiptStatus})'
                              : ''),
                  ].join(' · ')),
                  trailing: _selected == t.salesInvoice
                      ? Icon(Icons.check_circle,
                          color: theme.colorScheme.primary)
                      : null,
                  onTap: () => setState(() {
                    _selected = t.salesInvoice;
                    _selectedNumber = t.displayNumber;
                  }),
                ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('chat-receipt-manual'),
                    controller: _manual,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      labelText: chatBi(context, 'Or type an order number',
                          'أو اكتب رقم أوردر'),
                    ),
                    onSubmitted: (_) => _findManual(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey('chat-receipt-find'),
                  onPressed: _findManual,
                  child: Text(chatBi(context, 'Find', 'بحث')),
                ),
              ],
            ),
            if (_manualMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_manualMessage!,
                    key: const ValueKey('chat-receipt-manual-msg'),
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            const SizedBox(height: 12),
            Text(chatBi(context, 'Method', 'طريقة الدفع'),
                style: theme.textTheme.labelLarge),
            Wrap(
              spacing: 8,
              children: [
                for (final m in chatReceiptMethods)
                  ChoiceChip(
                    key: ValueKey('chat-receipt-method-$m'),
                    label: Text(m),
                    selected: _method == m,
                    onSelected: (_) => setState(() => _method = m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('chat-receipt-amount'),
              controller: _amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: chatBi(context, 'Amount (blank = order total)',
                    'المبلغ (فاضي = إجمالي الأوردر)'),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  key: const ValueKey('chat-receipt-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('chat-receipt-confirm'),
                onPressed: _selected == null || _busy ? null : _confirm,
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(chatBi(context, 'Add receipt', 'إضافة الإيصال')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
