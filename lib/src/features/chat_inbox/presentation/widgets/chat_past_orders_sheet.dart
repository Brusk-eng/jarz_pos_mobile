import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../data/models/chat_past_orders.dart';
import '../../state/chat_providers.dart';
import '../chat_bidi.dart';
import '../chat_labels.dart';

/// Places a phone call (the courier's number). Overridden in tests.
typedef ChatPhoneCaller = Future<bool> Function(String phone);

/// Dials [phone] with the platform dialler; false when nothing handled it.
Future<bool> chatCallPhone(String phone) async {
  final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (cleaned.isEmpty) return false;
  try {
    return await launchUrl(
      Uri(scheme: 'tel', path: cleaned),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

/// The linked customer's past orders in a tall sheet. Resolves to the
/// invoice name of the order staff chose to "Order again", or null when the
/// sheet was closed without one.
Future<String?> showChatPastOrdersSheet(
  BuildContext context, {
  required String conversation,
  String? customerName,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, controller) => ChatPastOrdersView(
        conversation: conversation,
        customerName: customerName,
        scrollController: controller,
        onOrderAgain: (invoice) => Navigator.of(sheetContext).pop(invoice),
      ),
    ),
  );
}

/// The body of the past-orders sheet: loading, error (retry), empty, or one
/// card per order, newest first.
class ChatPastOrdersView extends ConsumerWidget {
  const ChatPastOrdersView({
    super.key,
    required this.conversation,
    required this.onOrderAgain,
    this.customerName,
    this.scrollController,
    this.onCall = chatCallPhone,
  });

  final String conversation;
  final String? customerName;
  final ScrollController? scrollController;

  /// Called with the invoice name of the order to repeat.
  final ValueChanged<String> onOrderAgain;
  final ChatPhoneCaller onCall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final async = ref.watch(chatCustomerOrdersProvider(conversation));
    final count = async.valueOrNull?.orders.length;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            count == null || count == 0
                ? chatBi(context, 'Past orders', 'الطلبات السابقة')
                : '${chatBi(context, 'Past orders', 'الطلبات السابقة')} '
                    '(${formatCount(context, count)})',
            key: const ValueKey('chat-past-orders-title'),
            style: theme.textTheme.titleMedium,
          ),
          if (customerName != null && customerName!.trim().isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: ChatBidiText(
                customerName!,
                linkify: false,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );

    final List<Widget> body = async.when(
      skipLoadingOnRefresh: false,
      loading: () => const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(
            child: CircularProgressIndicator(
              key: ValueKey('chat-past-orders-loading'),
            ),
          ),
        ),
      ],
      error: (e, _) => [
        _Message(
          key: const ValueKey('chat-past-orders-error'),
          icon: Icons.cloud_off,
          text: context.userErrorMessage(
            e,
            fallback: chatBi(
              context,
              'Could not load the past orders.',
              'تعذّر تحميل الطلبات السابقة.',
            ),
          ),
          action: OutlinedButton(
            key: const ValueKey('chat-past-orders-retry'),
            onPressed: () =>
                ref.invalidate(chatCustomerOrdersProvider(conversation)),
            child: Text(context.l10n.commonRetry),
          ),
        ),
      ],
      data: (data) {
        if (data.orders.isEmpty) {
          return [
            _Message(
              key: const ValueKey('chat-past-orders-empty'),
              icon: Icons.receipt_long_outlined,
              text: data.customer == null
                  ? chatBi(
                      context,
                      'Link a customer to this chat to see their past orders.',
                      'اربط عميلًا بالمحادثة لعرض طلباته السابقة.',
                    )
                  : chatBi(context, 'No previous orders', 'لا توجد طلبات سابقة'),
            ),
          ];
        }
        return [
          for (final order in data.orders)
            ChatPastOrderCard(
              key: ValueKey('chat-past-order-${order.name}'),
              order: order,
              onOrderAgain: onOrderAgain,
              onCall: onCall,
            ),
        ];
      },
    );

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [header, ...body],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: 12),
            action!,
          ],
        ],
      ),
    );
  }
}

/// The board state ("Delivered") in the app language; unknown states stay as
/// the server sent them.
String chatOrderStateLabel(BuildContext context, String state) {
  final ar = switch (state.trim().toLowerCase()) {
    'delivered' => 'تم التوصيل',
    'out for delivery' => 'خرج للتوصيل',
    'received' => 'تم الاستلام',
    'in progress' || 'preparing' => 'قيد التحضير',
    'ready' => 'جاهز',
    'cancelled' => 'ملغي',
    'returned' => 'مرتجع',
    'paid' => 'مدفوع',
    'unpaid' => 'غير مدفوع',
    'draft' => 'مسودة',
    _ => state,
  };
  return chatBi(context, state, ar);
}

String _returnLabel(BuildContext context, String status) {
  final ar = switch (status.trim().toLowerCase()) {
    'returned' => 'مرتجع',
    'partially returned' => 'مرتجع جزئيًا',
    _ => status,
  };
  return chatBi(context, status, ar);
}

/// One past order: a header (number, date, total, state), the lines and
/// delivery details when expanded, and "Order again".
class ChatPastOrderCard extends StatefulWidget {
  const ChatPastOrderCard({
    super.key,
    required this.order,
    required this.onOrderAgain,
    this.onCall = chatCallPhone,
  });

  final ChatPastOrder order;
  final ValueChanged<String> onOrderAgain;
  final ChatPhoneCaller onCall;

  @override
  State<ChatPastOrderCard> createState() => _ChatPastOrderCardState();
}

class _ChatPastOrderCardState extends State<ChatPastOrderCard> {
  bool _expanded = false;

  ChatPastOrder get _order => widget.order;

  Future<void> _call(String phone) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = chatBi(
      context,
      "Couldn't place the call: $phone",
      'تعذّر الاتصال: $phone',
    );
    final ok = await widget.onCall(phone);
    if (!ok) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = _order;
    final postedAt = order.postedAt;
    final boldSmall =
        theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600);

    final header = InkWell(
      key: ValueKey('chat-past-order-toggle-${order.name}'),
      onTap: () => setState(() => _expanded = !_expanded),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        order.wooOrderId != null
                            ? '#${order.wooOrderId}'
                            : order.name,
                        textDirection: TextDirection.ltr,
                        style: boldSmall,
                      ),
                      if (postedAt != null) ...[
                        const Text('·'),
                        Text(
                          formatDate(context, postedAt, pattern: 'd MMM yyyy'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                      const Text('·'),
                      Text(
                        formatCurrency(context, order.grandTotal),
                        style: boldSmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (order.state != null)
                        _Pill(
                          chatOrderStateLabel(context, order.state!),
                          background: scheme.secondaryContainer,
                          foreground: scheme.onSecondaryContainer,
                        ),
                      if (order.isPickup)
                        _Pill(
                          chatBi(context, 'Pickup', 'استلام من الفرع'),
                          background: scheme.tertiaryContainer,
                          foreground: scheme.onTertiaryContainer,
                        ),
                      if (order.returnStatus != null)
                        _Pill(
                          _returnLabel(context, order.returnStatus!),
                          background: scheme.errorContainer,
                          foreground: scheme.onErrorContainer,
                        ),
                    ],
                  ),
                  if (!_expanded && order.lines.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ChatBidiText(
                      order.linesSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      linkify: false,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          ],
        ),
      ),
    );

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              key: ValueKey('chat-past-order-details-${order.name}'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: _details(context),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: order.canReorder
                      ? const SizedBox.shrink()
                      : Text(
                          chatBi(
                            context,
                            'This order cannot be repeated.',
                            'لا يمكن تكرار هذا الطلب.',
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: ValueKey('chat-order-again-${order.name}'),
                  onPressed: order.canReorder
                      ? () => widget.onOrderAgain(order.name)
                      : null,
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(chatBi(context, 'Order again', 'اطلب مرة أخرى')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    final order = _order;
    final deliveryDate = DateTime.tryParse(order.deliveryDate ?? '');
    final address = [
      if (order.address != null) order.address!,
      if (order.territory != null &&
          !(order.address ?? '').contains(order.territory!))
        order.territory!,
    ].join(' · ');
    final slot = [
      if (deliveryDate != null)
        formatDate(context, deliveryDate, pattern: 'EEE d MMM'),
      if (order.deliverySlotLabel != null) order.deliverySlotLabel!,
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (order.lines.isEmpty)
          Text(
            chatBi(context, 'No items on this order.', 'لا توجد أصناف في هذا الطلب.'),
            style: theme.textTheme.bodySmall,
          ),
        for (final line in order.lines) _LineView(line: line),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  chatBi(context, 'Total', 'الإجمالي'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                formatCurrency(context, order.grandTotal),
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
        ),
        const Divider(height: 12),
        if (order.isPickup)
          _InfoRow(
            icon: Icons.storefront_outlined,
            text: chatBi(context, 'Pickup from the branch', 'استلام من الفرع'),
          )
        else if (address.isNotEmpty)
          _InfoRow(icon: Icons.place_outlined, text: address),
        if (slot.isNotEmpty) _InfoRow(icon: Icons.schedule, text: slot),
        if (order.paymentMethod != null)
          _InfoRow(
            icon: Icons.payments_outlined,
            text: '${chatBi(context, 'Payment', 'الدفع')}: ${order.paymentMethod}',
          ),
        if (order.courier != null)
          _InfoRow(
            icon: Icons.delivery_dining_outlined,
            text: '${chatBi(context, 'Courier', 'المندوب')}: ${order.courier}',
            trailing: order.courierPhone == null
                ? null
                : IconButton(
                    key: ValueKey('chat-past-order-call-${order.name}'),
                    tooltip: chatBi(context, 'Call the courier', 'اتصل بالمندوب'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.call_outlined),
                    onPressed: () => _call(order.courierPhone!),
                  ),
          ),
        _InfoRow(
          icon: Icons.receipt_outlined,
          text: [
            order.name,
            if (order.status != null)
              chatOrderStateLabel(context, order.status!),
          ].join(' · '),
        ),
      ],
    );
  }
}

class _LineView extends StatelessWidget {
  const _LineView({required this.line});

  final ChatPastOrderLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '×${chatQtyLabel(line.qty)}',
                textDirection: TextDirection.ltr,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChatBidiText(
                  line.itemName,
                  linkify: false,
                  style: line.isBundle
                      ? theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600)
                      : theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: 8),
              if (line.free)
                _Pill(
                  chatBi(context, 'Free', 'مجاني'),
                  background: scheme.tertiaryContainer,
                  foreground: scheme.onTertiaryContainer,
                )
              else
                Text(
                  formatCurrency(context, line.amount),
                  style: theme.textTheme.bodyMedium,
                ),
            ],
          ),
          if (line.isBundle && line.children.isNotEmpty && line.qty > 1)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, top: 2),
              child: Text(
                chatBi(context, 'In each box:', 'في كل علبة:'),
                style: small?.copyWith(fontStyle: FontStyle.italic),
              ),
            ),
          for (final child in line.children)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '×${chatQtyLabel(child.qty)}',
                    textDirection: TextDirection.ltr,
                    style: small,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChatBidiText(
                      child.itemName,
                      linkify: false,
                      style: small,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, this.trailing});

  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(
            child: ChatBidiText(
              text,
              linkify: false,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.background, required this.foreground});

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}
