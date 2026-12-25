// "Send with inDrive": hand a delivery order over to the inDrive app.
//
// inDrive has no public API, so nothing is booked from here. The sheet opens
// inDrive in courier mode with the branch as pickup and the customer as
// destination, and keeps the details ready to paste for what the link cannot
// carry (the phones). Nothing comes back from inDrive.
//
// The link format is not documented. `action=courier` is from inDrive's own
// site; `end_*` is from a link another site opens inDrive with; `start_*` is
// its counterpart, assumed. inDrive may ignore any of them, hence the copies.
//
// Strings are inline Arabic/English and the icons are glyphs the app already
// ships, so this can go out as a Shorebird patch (see courier_contact_sheet).
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/kanban_models.dart';

/// Opens [uri] outside the app. Returns whether something handled it.
typedef InDriveLauncher = Future<bool> Function(Uri uri);

/// A point on the map with the text inDrive shows for it.
typedef InDrivePlace = ({double latitude, double longitude, String name});

/// Opens inDrive with [pickup] and [destination] filled in; a missing one is
/// left out. [courier] false is the plain ride link, for when courier mode
/// ignores the locations.
Uri inDriveUri({
  InDrivePlace? pickup,
  InDrivePlace? destination,
  bool courier = true,
}) {
  List<String> point(String prefix, InDrivePlace? place) => [
        if (place != null) ...[
          '${prefix}_latitude=${place.latitude.toStringAsFixed(6)}',
          '${prefix}_longitude=${place.longitude.toStringAsFixed(6)}',
          if (place.name.isNotEmpty)
            // Not Uri(queryParameters:), which writes a space as "+".
            '${prefix}_name=${Uri.encodeComponent(place.name)}',
        ],
      ];
  final query = [
    if (courier) 'action=courier',
    ...point('start', pickup),
    ...point('end', destination),
    'source=super_app',
  ].join('&');
  return Uri.parse('${courier ? 'indriver' : 'indrive'}://open/client/city?$query');
}

/// The branch [profileName] as a pickup point, from the `get_pos_profiles`
/// rows. Null when the branch has no saved location or the server predates it.
InDrivePlace? inDriveBranchPlace(
  List<Map<String, dynamic>> profiles,
  String? profileName,
) {
  final wanted = profileName?.trim() ?? '';
  if (wanted.isEmpty) return null;
  for (final profile in profiles) {
    if (profile['name']?.toString() != wanted) continue;
    final lat = double.tryParse('${profile['latitude']}');
    final lng = double.tryParse('${profile['longitude']}');
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return (latitude: lat, longitude: lng, name: 'Jarz $wanted');
  }
  return null;
}

/// inDrive's own "Courier Delivery" web link: opens the app when it is
/// installed, the store page when it is not. The only one a browser can open;
/// it carries no locations.
final Uri inDriveCourierWebUri =
    Uri.parse('https://indriver.onelink.me/5uWP/a6azt8e6');

Future<bool> defaultInDriveLauncher(Uri uri) async {
  // Not gated on canLaunchUrl: on Android 11+ it answers false for any scheme
  // missing from the manifest <queries>, even when the app is installed.
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('indrive_handoff: launch failed for ${uri.scheme}: $e');
    return false;
  }
}

/// A live delivery order. Pickups are never driven to, and a delivered,
/// cancelled or returned order is past needing a courier.
bool canSendWithInDrive(InvoiceCard invoice) =>
    !invoice.isReturn && invoice.showsLocationPinBadge;

/// "30.044420,31.235712", or null when the order has no usable pin.
String? inDrivePinText(InvoiceCard invoice) {
  final lat = invoice.addressLatitude;
  final lng = invoice.addressLongitude;
  if (!invoice.hasLocationPin || lat == null || lng == null) return null;
  if (lat == 0 && lng == 0) return null;
  return '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
}

/// [phone] without spaces or dashes, or null when it holds no digits.
String? inDrivePhoneText(String? phone) {
  final cleaned = (phone ?? '').replaceAll(RegExp(r'[^\d+]'), '');
  return cleaned.replaceAll('+', '').isEmpty ? null : cleaned;
}

String _tr(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

/// Menu entry and sheet title.
String inDriveActionLabel(BuildContext context) =>
    _tr(context, 'Send with inDrive', 'إرسال مع إن درايف');

/// Opens the inDrive sheet for [invoice].
Future<void> showInDriveHandoffSheet(
  BuildContext context, {
  required InvoiceCard invoice,
  String? customerPhone,
  InDrivePlace? pickup,
  InDriveLauncher launcher = defaultInDriveLauncher,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => InDriveHandoffSheet(
      invoice: invoice,
      customerPhone: customerPhone,
      pickup: pickup,
      launcher: launcher,
    ),
  );
}

class InDriveHandoffSheet extends StatefulWidget {
  const InDriveHandoffSheet({
    super.key,
    required this.invoice,
    this.customerPhone,
    this.pickup,
    this.launcher = defaultInDriveLauncher,
    this.isWeb = kIsWeb,
  });

  final InvoiceCard invoice;

  /// Falls back to the phone on [invoice].
  final String? customerPhone;

  /// The branch the order leaves from, when its location is known.
  final InDrivePlace? pickup;
  final InDriveLauncher launcher;
  final bool isWeb;

  @override
  State<InDriveHandoffSheet> createState() => _InDriveHandoffSheetState();
}

class _InDriveHandoffSheetState extends State<InDriveHandoffSheet> {
  /// Which row was copied last, so the tick shows inside the sheet: a snackbar
  /// would be hidden behind it.
  String? _copied;
  bool _opening = false;
  bool _failed = false;

  String? get _pin => inDrivePinText(widget.invoice);
  String? get _phone =>
      inDrivePhoneText(widget.customerPhone) ??
      inDrivePhoneText(widget.invoice.customerPhone);
  String? get _address {
    final text = widget.invoice.fullAddress.trim();
    return text.isEmpty ? null : text;
  }

  InDrivePlace? get _destination {
    final lat = widget.invoice.addressLatitude;
    final lng = widget.invoice.addressLongitude;
    if (_pin == null || lat == null || lng == null) return null;
    return (
      latitude: lat,
      longitude: lng,
      name: _address ?? widget.invoice.customerName.trim(),
    );
  }

  Future<void> _copy(String key, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = key);
  }

  Future<void> _open({bool courier = true}) async {
    setState(() {
      _opening = true;
      _failed = false;
    });
    // Copy each detail in turn, the drop-off last. The last one is what a
    // plain paste gives; keyboards that keep a clipboard history offer all.
    final details = [
      _phone,
      _address,
      _pin,
    ].whereType<String>().toList();
    for (final (i, text) in details.indexed) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 300));
      try {
        await Clipboard.setData(ClipboardData(text: text));
      } catch (e) {
        // A refused clipboard must not stop inDrive from opening.
        debugPrint('indrive_handoff: copy failed: $e');
      }
    }
    var ok = !widget.isWeb && await widget.launcher(
          inDriveUri(
            pickup: widget.pickup,
            destination: _destination,
            courier: courier,
          ),
        );
    if (!ok) ok = await widget.launcher(inDriveCourierWebUri);
    if (!mounted) return;
    setState(() {
      _opening = false;
      _failed = !ok;
      _copied = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invoice = widget.invoice;
    final customer = invoice.customerName.trim();
    final pin = _pin;
    final address = _address;
    final phone = _phone;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('indrive_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              inDriveActionLabel(context),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              [
                '${_tr(context, 'Order', 'طلب')} #${invoice.displayId}',
                if (customer.isNotEmpty) customer,
              ].join(' · '),
              style: theme.textTheme.bodyMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            if (pin != null)
              _DetailRow(
                rowKey: 'pin',
                icon: Icons.location_on,
                label: _tr(context, 'Customer location', 'موقع العميل'),
                value: pin,
                ltr: true,
                copied: _copied == 'pin',
                onCopy: () => _copy('pin', pin),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _tr(
                    context,
                    'No map location saved for this order. Use the address.',
                    'لا يوجد موقع محفوظ على الخريطة لهذا الطلب. استخدم العنوان.',
                  ),
                  key: const ValueKey('indrive_no_pin'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.orange[900],
                  ),
                ),
              ),
            if (address != null)
              _DetailRow(
                rowKey: 'address',
                icon: Icons.place,
                label: _tr(context, 'Address', 'العنوان'),
                value: address,
                copied: _copied == 'address',
                onCopy: () => _copy('address', address),
              ),
            if (phone != null)
              _DetailRow(
                rowKey: 'phone',
                icon: Icons.phone,
                label: _tr(
                  context,
                  'Customer phone (receiver)',
                  'هاتف العميل (المستلم)',
                ),
                value: phone,
                ltr: true,
                copied: _copied == 'phone',
                onCopy: () => _copy('phone', phone),
              ),
            const SizedBox(height: 4),
            Text(
              _tr(
                context,
                'Check the pickup and destination in inDrive, then paste the '
                    'phone.',
                'راجع مكان الاستلام والتسليم في إن درايف، ثم الصق رقم الهاتف.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.grey[700],
              ),
            ),
            if (_failed) ...[
              const SizedBox(height: 8),
              Text(
                _tr(
                  context,
                  'Could not open inDrive. Check that it is installed.',
                  'تعذّر فتح إن درايف. تأكد من أنه مثبت على الهاتف.',
                ),
                key: const ValueKey('indrive_failed'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.red[700],
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('indrive_open'),
              onPressed: _opening ? null : _open,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(_tr(context, 'Open inDrive', 'فتح إن درايف')),
            ),
            if (!widget.isWeb && _destination != null)
              TextButton(
                key: const ValueKey('indrive_open_ride'),
                onPressed: _opening ? null : () => _open(courier: false),
                child: Text(
                  _tr(
                    context,
                    'Locations empty? Open it this way',
                    'الأماكن فاضية؟ افتحه من هنا',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.rowKey,
    required this.icon,
    required this.label,
    required this.value,
    required this.copied,
    required this.onCopy,
    this.ltr = false,
  });

  final String rowKey;
  final IconData icon;
  final String label;
  final String value;
  final bool copied;
  final VoidCallback onCopy;

  /// Phone numbers and coordinates read left-to-right in Arabic too.
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final valueText = Text(
      value,
      key: ValueKey('indrive_value_$rowKey'),
      textDirection: ltr ? TextDirection.ltr : null,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.grey[700]),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
                valueText,
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: ValueKey('indrive_copy_$rowKey'),
            onPressed: onCopy,
            icon: const Icon(Icons.copy, size: 16),
            label: Text(
              copied
                  ? _tr(context, 'Copied', 'تم النسخ')
                  : _tr(context, 'Copy', 'نسخ'),
            ),
          ),
        ],
      ),
    );
  }
}
