// Who is delivering this order, and one tap to reach them.
//
// The Kanban card shows a compact courier chip; tapping it opens
// [CourierContactSheet]. The expanded card shows [CourierContactSection].
// Both share the call / WhatsApp / copy actions defined here.
//
// Strings are inline Arabic/English rather than new `.arb` keys: an `.arb`
// edit forces a full APK, and this has to ship as a Shorebird patch. Icons are
// reused from glyphs already in the app's tree-shaken MaterialIcons font
// (`delivery_dining`, `call`, `chat_outlined`, `copy`, `phone`): a new glyph
// changes an asset and makes the Shorebird patch fail.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../printing/receipt/receipt_share.dart' show whatsappMsisdn;
import '../models/courier_run_progress.dart';
import '../models/kanban_models.dart';

/// Opens [uri] outside the app. Returns whether something handled it.
typedef CourierUriLauncher = Future<bool> Function(Uri uri);

Future<bool> defaultCourierUriLauncher(Uri uri) async {
  try {
    if (uri.scheme == 'https') {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return await launchUrl(uri);
  } catch (e) {
    debugPrint('courier_contact: launch failed for $uri: $e');
    return false;
  }
}

bool _isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

String _tr(BuildContext context, String en, String ar) =>
    _isArabic(context) ? ar : en;

/// The courier's phone as given, or null when absent / blank.
String? courierPhoneOf(InvoiceCard invoice) {
  final phone = invoice.courierPhone?.trim();
  return (phone == null || phone.isEmpty) ? null : phone;
}

/// Whether the card should show who is delivering it: a courier is assigned
/// and the order is a delivery (a pickup never has one worth showing).
bool hasAssignedCourier(InvoiceCard invoice) {
  if (invoice.isPickup) return false;
  final label = invoice.courierRunLabel;
  return label != null && label.isNotEmpty;
}

/// `tel:` URI for [phone], or null when it holds no digits.
Uri? courierCallUri(String? phone) {
  final cleaned = (phone ?? '').replaceAll(RegExp(r'[^\d+]'), '');
  if (cleaned.replaceAll('+', '').isEmpty) return null;
  return Uri(scheme: 'tel', path: cleaned);
}

/// `https://wa.me/<msisdn>` for [phone], or null when it holds no digits.
/// Never opens WhatsApp without a number: that would let staff message the
/// wrong chat.
Uri? courierWhatsappUri(String? phone) {
  final msisdn = whatsappMsisdn(phone);
  if (msisdn.isEmpty) return null;
  return Uri.parse('https://wa.me/$msisdn');
}

/// "Courier" section / sheet title.
String courierTitle(BuildContext context) =>
    _tr(context, 'Courier', 'مندوب التوصيل');

/// "Rider" for an Employee courier, "Delivery company" for a Supplier, null
/// when the party type is unknown.
String? courierTypeLabel(BuildContext context, String? partyType) {
  switch ((partyType ?? '').trim().toLowerCase()) {
    case 'employee':
      return _tr(context, 'Rider', 'مندوب');
    case 'supplier':
      return _tr(context, 'Delivery company', 'شركة توصيل');
    default:
      return null;
  }
}

String _noPhoneText(BuildContext context) => _tr(
      context,
      'No phone number on file for this courier',
      'لا يوجد رقم هاتف مسجل لهذا المندوب',
    );

void _snack(ScaffoldMessengerState? messenger, String text, {Color? color}) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// Dials the courier. Shows a snackbar when no dialer opened.
Future<void> callCourier(
  BuildContext context,
  String phone, {
  CourierUriLauncher launcher = defaultCourierUriLauncher,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failText = context.l10n.invoiceCannotCall;
  final uri = courierCallUri(phone);
  final ok = uri != null && await launcher(uri);
  if (!ok) _snack(messenger, failText, color: Colors.red);
}

/// Opens the courier's WhatsApp chat. Shows a snackbar when it cannot.
Future<void> whatsappCourier(
  BuildContext context,
  String phone, {
  CourierUriLauncher launcher = defaultCourierUriLauncher,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failText = _tr(context, 'Could not open WhatsApp', 'تعذّر فتح واتساب');
  final uri = courierWhatsappUri(phone);
  final ok = uri != null && await launcher(uri);
  if (!ok) _snack(messenger, failText, color: Colors.red);
}

/// Copies the courier's number to the clipboard and confirms it.
Future<void> copyCourierPhone(BuildContext context, String phone) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
  final doneText = context.l10n.invoiceCopiedNumber(cleaned);
  await Clipboard.setData(ClipboardData(text: cleaned));
  _snack(messenger, doneText, color: Colors.green[600]);
}

/// "Stop 3 · 2/5 delivered · 1 missed" for the run this order is on, or null.
String? courierRunSummary(
  BuildContext context,
  InvoiceCard invoice,
  CourierRunProgress? progress,
) {
  if (progress == null) return null;
  final l10n = context.l10n;
  final parts = <String>[];
  final stop = invoice.stopNumber;
  if (stop != null) parts.add(l10n.kanbanRunStopLabel(stop));
  parts.add(l10n.kanbanRunProgressLabel(progress.delivered, progress.total));
  if (progress.hasFailures) parts.add(l10n.kanbanRunFailedLabel(progress.failed));
  return parts.join(' · ');
}

/// Opens the courier contact sheet for [invoice].
Future<void> showCourierContactSheet(
  BuildContext context, {
  required InvoiceCard invoice,
  CourierRunProgress? runProgress,
  CourierUriLauncher launcher = defaultCourierUriLauncher,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => CourierContactSheet(
      invoice: invoice,
      runProgress: runProgress,
      launcher: launcher,
    ),
  );
}

/// Bottom sheet: the courier's name, type, number and the ways to reach them,
/// plus the order it is about.
class CourierContactSheet extends StatelessWidget {
  const CourierContactSheet({
    super.key,
    required this.invoice,
    this.runProgress,
    this.launcher = defaultCourierUriLauncher,
  });

  final InvoiceCard invoice;
  final CourierRunProgress? runProgress;
  final CourierUriLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = invoice.courierRunLabel ?? '';
    final typeLabel = courierTypeLabel(context, invoice.courierPartyType);
    final phone = courierPhoneOf(invoice);
    final whatsapp = courierWhatsappUri(phone);
    final runSummary = courierRunSummary(context, invoice, runProgress);
    final customer = invoice.customerName.trim();
    final orderLine = [
      '${_tr(context, 'Order', 'طلب')} #${invoice.displayId}',
      if (customer.isNotEmpty) customer,
    ].join(' · ');

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('courier_contact_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              courierTitle(context),
              style: theme.textTheme.labelLarge?.copyWith(
                color: Colors.grey[700],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.indigo.withValues(alpha: 0.1),
                  child: Icon(Icons.delivery_dining, color: Colors.indigo[700]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (typeLabel != null)
                        Text(
                          typeLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.grey[700],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              orderLine,
              style: theme.textTheme.bodyMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (runSummary != null) ...[
              const SizedBox(height: 2),
              Text(
                runSummary,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.indigo[700],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (phone == null)
              Text(
                _noPhoneText(context),
                key: const ValueKey('courier_sheet_no_phone'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.grey[700],
                  fontStyle: FontStyle.italic,
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey[300]!),
                ),
                child: Row(
                  children: [
                    Icon(Icons.phone, size: 18, color: Colors.grey[700]),
                    const SizedBox(width: 8),
                    Expanded(
                      // A phone number reads left-to-right in Arabic too.
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: SelectableText(
                          phone,
                          key: const ValueKey('courier_sheet_phone'),
                          textAlign: _isArabic(context)
                              ? TextAlign.right
                              : TextAlign.left,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('courier_sheet_call'),
                    onPressed: () =>
                        callCourier(context, phone, launcher: launcher),
                    icon: const Icon(Icons.call, size: 18),
                    label: Text(_tr(context, 'Call', 'اتصال')),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green[700],
                    ),
                  ),
                  if (whatsapp != null)
                    OutlinedButton.icon(
                      key: const ValueKey('courier_sheet_whatsapp'),
                      onPressed: () =>
                          whatsappCourier(context, phone, launcher: launcher),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: Text(_tr(context, 'WhatsApp', 'واتساب')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.green[800],
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('courier_sheet_copy'),
                    onPressed: () async {
                      // Close first so the confirmation is not hidden
                      // behind the sheet.
                      final navigator = Navigator.of(context);
                      final messengerContext = navigator.context;
                      await navigator.maybePop();
                      if (!messengerContext.mounted) return;
                      await copyCourierPhone(messengerContext, phone);
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: Text(_tr(context, 'Copy number', 'نسخ الرقم')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The courier block in the expanded card: title, name, number, Call and
/// WhatsApp. Render only when [hasAssignedCourier] is true.
class CourierContactSection extends StatelessWidget {
  const CourierContactSection({
    super.key,
    required this.invoice,
    this.launcher = defaultCourierUriLauncher,
  });

  final InvoiceCard invoice;
  final CourierUriLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final name = invoice.courierRunLabel ?? '';
    final typeLabel = courierTypeLabel(context, invoice.courierPartyType);
    final phone = courierPhoneOf(invoice);
    final whatsapp = courierWhatsappUri(phone);

    return Padding(
      key: const ValueKey('courier_contact_section'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            courierTitle(context),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.delivery_dining, size: 16, color: Colors.indigo[700]),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  typeLabel == null ? name : '$name · $typeLabel',
                  style: TextStyle(fontSize: 12, color: Colors.grey[800]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (phone == null)
            Text(
              _noPhoneText(context),
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[700],
                fontStyle: FontStyle.italic,
              ),
            )
          else ...[
            Row(
              children: [
                Icon(Icons.phone, size: 14, color: Colors.grey[700]),
                const SizedBox(width: 6),
                Flexible(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      phone,
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, color: Colors.grey[800]),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('courier_section_call'),
                  onPressed: () =>
                      callCourier(context, phone, launcher: launcher),
                  icon: const Icon(Icons.call, size: 16),
                  label: Text(_tr(context, 'Call', 'اتصال')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.green[700],
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                if (whatsapp != null)
                  OutlinedButton.icon(
                    key: const ValueKey('courier_section_whatsapp'),
                    onPressed: () =>
                        whatsappCourier(context, phone, launcher: launcher),
                    icon: const Icon(Icons.chat_outlined, size: 16),
                    label: Text(_tr(context, 'WhatsApp', 'واتساب')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.green[800],
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact one-line chip for the card face: courier name (ellipsized), and a
/// small call button when a number is on file. Tapping the chip runs [onTap]
/// (the card opens the contact sheet).
class CourierChip extends StatelessWidget {
  const CourierChip({
    super.key,
    required this.invoice,
    required this.onTap,
    this.launcher = defaultCourierUriLauncher,
  });

  final InvoiceCard invoice;
  final VoidCallback onTap;
  final CourierUriLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final color = Colors.indigo[700]!;
    final name = invoice.courierRunLabel ?? '';
    final phone = courierPhoneOf(invoice);

    return Tooltip(
      message: '${courierTitle(context)}: $name',
      child: Material(
        color: color.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: color.withValues(alpha: 0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('courier_chip'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, end: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delivery_dining, size: 12, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ),
                if (phone != null)
                  InkWell(
                    key: const ValueKey('courier_chip_call'),
                    onTap: () => callCourier(context, phone, launcher: launcher),
                    customBorder: const CircleBorder(),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 4, 2),
                      child: Icon(Icons.phone, size: 12, color: Colors.green[700]),
                    ),
                  )
                else
                  const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
