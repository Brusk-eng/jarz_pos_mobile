import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../data/partner_settlements_service.dart';

/// One calendar day's unsettled Sales Partner orders.
class _OrderDay {
  _OrderDay(this.key, this.orders);

  /// `yyyy-MM-dd`, or empty for a row with no date.
  final String key;
  final List<Map<String, dynamic>> orders;

  double _sum(String field) => orders.fold(
    0.0,
    (sum, o) => sum + ((o[field] as num?)?.toDouble() ?? 0.0),
  );

  double get fees => _sum('fee');

  double _feesFor(bool online) => orders
      .where((o) => _SalesPartnerSettleScreenState._isOnline(o) == online)
      .fold(0.0, (sum, o) => sum + ((o['fee'] as num?)?.toDouble() ?? 0.0));

  double get onlineFees => _feesFor(true);
  double get cashFees => _feesFor(false);
}

/// Review screen for one Sales Partner's unsettled commission: the orders
/// grouped by day in collapsible sections, each with the day's commission
/// total and its online / cash split, so the list can be checked against the
/// partner's statement one day at a time before settling.
///
/// Settling is unchanged: the backend posts ONE commission + VAT journal entry
/// for every unsettled order of the partner, so there is no per-order ticking
/// here (unlike the Delivery Partner screen).
class SalesPartnerSettleScreen extends ConsumerStatefulWidget {
  const SalesPartnerSettleScreen({super.key, required this.salesPartner});

  final String salesPartner;

  @override
  ConsumerState<SalesPartnerSettleScreen> createState() =>
      _SalesPartnerSettleScreenState();
}

class _SalesPartnerSettleScreenState
    extends ConsumerState<SalesPartnerSettleScreen> {
  List<Map<String, dynamic>> _orders = const [];
  bool _loading = true;
  bool _submitting = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = ref.read(partnerSettlementsServiceProvider);
      final orders = await service.getSalesPartnerUnsettledDetails(
        widget.salesPartner,
      );
      if (!mounted) return;
      setState(() => _orders = orders);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static bool _isOnline(Map<String, dynamic> order) =>
      (order['payment_mode'] ?? '').toString().trim().toLowerCase() == 'online';

  double _total(String field) => _orders.fold(
    0.0,
    (sum, o) => sum + ((o[field] as num?)?.toDouble() ?? 0.0),
  );

  /// Orders grouped by calendar day (the server's local date, i.e. the first
  /// 10 characters of the Datetime), oldest day first.
  List<_OrderDay> get _ordersByDay {
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final order in _orders) {
      final raw = (order['date'] ?? '').toString().trim();
      final key = raw.length >= 10 ? raw.substring(0, 10) : raw;
      byDay.putIfAbsent(key, () => []).add(order);
    }
    final keys = byDay.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty) return b.isEmpty ? 0 : 1;
        if (b.isEmpty) return -1;
        return a.compareTo(b);
      });
    return [
      for (final key in keys)
        _OrderDay(
          key,
          byDay[key]!..sort(
            (a, b) => (a['date'] ?? '').toString().compareTo(
              (b['date'] ?? '').toString(),
            ),
          ),
        ),
    ];
  }

  Future<void> _confirmAndSettle() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final base = _total('base');
    final vat = _total('vat');
    final total = _total('fee');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogL10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(dialogL10n.partnerSettlementSalesConfirmTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dialogL10n.partnerSettlementSalesConfirmMessage),
              const SizedBox(height: 12),
              Text(dialogL10n.partnerSettlementOrderCount(_orders.length)),
              const Divider(height: 20),
              _line(
                dialogL10n.partnerSettlementCommissionLabel,
                formatCurrency(dialogContext, base),
              ),
              _line(
                dialogL10n.partnerSettlementVatLabel,
                formatCurrency(dialogContext, vat),
              ),
              const Divider(height: 20),
              _line(
                dialogL10n.partnerSettlementFeeTotalLabel,
                formatCurrency(dialogContext, total),
                emphasize: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogL10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogL10n.commonConfirm),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final service = ref.read(partnerSettlementsServiceProvider);
      final result = await service.settleSalesPartner(
        salesPartner: widget.salesPartner,
      );
      if (!mounted) return;
      final journalEntry = result['journal_entry'];
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            journalEntry == null
                ? l10n.partnerSettlementSalesNothingToSettle
                : l10n.partnerSettlementSettledMessage('$journalEntry'),
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.userErrorMessage(e.toString()))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _line(String label, String value, {bool emphasize = false}) {
    final style = emphasize
        ? const TextStyle(fontWeight: FontWeight.w700)
        : const TextStyle();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value, style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(widget.salesPartner)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.userErrorMessage(_error.toString())),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _load,
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            )
          : _buildContent(context, l10n),
      bottomNavigationBar: (_loading || _error != null)
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _line(
                      l10n.partnerSettlementCommissionLabel,
                      formatCurrency(context, _total('base')),
                    ),
                    _line(
                      l10n.partnerSettlementVatLabel,
                      formatCurrency(context, _total('vat')),
                    ),
                    const Divider(),
                    _line(
                      l10n.partnerSettlementFeeTotalLabel,
                      formatCurrency(context, _total('fee')),
                      emphasize: true,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: (_submitting || _orders.isEmpty)
                            ? null
                            : _confirmAndSettle,
                        icon: _submitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.handshake_outlined),
                        label: Text(
                          l10n.partnerSettlementSettleCommissionButton,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildContent(BuildContext context, AppLocalizations l10n) {
    if (_orders.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.5,
              child: Center(
                child: Text(l10n.partnerSettlementSalesNothingToSettle),
              ),
            ),
          ],
        ),
      );
    }
    final days = _ordersByDay;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l10n.partnerSettlementOrderCount(_orders.length),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          for (final day in days)
            _buildDayGroup(
              context,
              l10n,
              day,
              initiallyExpanded: days.length == 1,
            ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildDayGroup(
    BuildContext context,
    AppLocalizations l10n,
    _OrderDay day, {
    required bool initiallyExpanded,
  }) {
    final theme = Theme.of(context);
    final dayLabel = day.key.isEmpty
        ? l10n.commonNotSpecified
        : formatDateString(context, day.key, pattern: 'EEE, MMM d, yyyy');

    return Card(
      key: ValueKey('sp-day-${day.key}'),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('sales-partner-settle-day-${day.key}'),
        initiallyExpanded: initiallyExpanded,
        title: Row(
          children: [
            Expanded(
              child: Text(
                dayLabel,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              formatCurrency(context, day.fees),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        subtitle: Text(
          '${l10n.partnerSettlementOrderCount(day.orders.length)} • '
          '${l10n.partnerSettlementOnlineCashSplit(formatCurrency(context, day.onlineFees), formatCurrency(context, day.cashFees))}',
          style: TextStyle(color: theme.hintColor, fontSize: 12),
        ),
        children: [
          const Divider(height: 1),
          for (final order in day.orders) _buildOrderTile(context, l10n, order),
        ],
      ),
    );
  }

  Widget _buildOrderTile(
    BuildContext context,
    AppLocalizations l10n,
    Map<String, dynamic> order,
  ) {
    final invoice = (order['invoice'] ?? '').toString();
    final customer = (order['customer_name'] ?? '').toString().trim();
    final fee = (order['fee'] as num?)?.toDouble() ?? 0.0;
    final rawMode = (order['payment_mode'] ?? '').toString().trim();
    final paymentMode = rawMode.isEmpty
        ? ''
        : _isOnline(order)
        ? l10n.commonOnline
        : l10n.paymentMethodCash;
    final rawDate = (order['date'] ?? '').toString().trim();
    final time = rawDate.length > 10
        ? formatDateString(context, rawDate, pattern: 'h:mm a')
        : null;
    final subtitle = [
      if (customer.isNotEmpty) customer,
      if (time != null) time,
      if (paymentMode.isNotEmpty) paymentMode,
    ].join(' • ');
    return ListTile(
      key: ValueKey((order['name'] ?? '').toString()),
      dense: true,
      title: Text(
        invoice.isEmpty
            ? l10n.partnerSettlementTripNoInvoice
            : l10n.partnerSettlementTripInvoiceLabel(invoice),
      ),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Text(
        formatCurrency(context, fee),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}
