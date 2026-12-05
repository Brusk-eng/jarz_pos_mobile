import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import 'checkin_messages.dart';
import 'checkin_models.dart';
import 'checkin_providers.dart';
import 'staff_location.dart';

enum _Phase { locating, ready, locationFailed, submitting, done, failed }

/// The two-step confirm: GPS fix, distance to the branch, map, then Confirm.
/// Pops with `true` when a punch was recorded.
class CheckinConfirmSheet extends ConsumerStatefulWidget {
  const CheckinConfirmSheet({super.key, required this.state});
  final CheckinState state;

  @override
  ConsumerState<CheckinConfirmSheet> createState() => _SheetState();
}

class _SheetState extends ConsumerState<CheckinConfirmSheet> {
  _Phase _phase = _Phase.locating;
  StaffPosition? _pos;
  LocationFailure? _fail;
  CheckResult? _result;
  String? _errorText;
  late DateTime _opened;

  CheckinState get s => widget.state;

  @override
  void initState() {
    super.initState();
    _opened = DateTime.now();
    _locate();
  }

  Future<void> _locate() async {
    if (!s.geolocationRequired) {
      setState(() => _phase = _Phase.ready);
      return;
    }
    setState(() => _phase = _Phase.locating);
    final r = await ref.read(staffLocationServiceProvider).current();
    if (!mounted) return;
    setState(() {
      if (r.position != null) {
        _pos = r.position;
        _phase = _Phase.ready;
      } else {
        _fail = r.failure;
        _phase = _Phase.locationFailed;
      }
    });
  }

  double? get _distance {
    final p = _pos;
    final sh = s.shift;
    if (p == null || sh == null || !sh.hasLocation) return null;
    return distanceMeters(p.latitude, p.longitude, sh.latitude!, sh.longitude!);
  }

  bool get _outside {
    final d = _distance;
    final r = s.shift?.radius;
    return d != null && r != null && r > 0 && d > r;
  }

  bool get _remoteOut => !s.isIn && s.canCheckoutAnywhere && _outside;

  Future<void> _confirm() async {
    final api = ref.read(staffApiProvider);
    setState(() => _phase = _Phase.submitting);
    try {
      final j = await api.post('$checkinApi.check', {
        'log_type': s.nextLogType,
        'latitude': _pos?.latitude ?? 0,
        'longitude': _pos?.longitude ?? 0,
        'accuracy': _pos?.accuracy,
        'client_time': formatClientTime(DateTime.now()),
      });
      final r = CheckResult.fromJson(j);
      if (!mounted) return;
      setState(() {
        _result = r;
        _phase = r.ok ? _Phase.done : _Phase.failed;
      });
      if (r.ok) ref.invalidate(staffCheckinStateProvider);
    } on StaffApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e.isNetwork ? null : e.message;
        _result = CheckResult(ok: false, code: e.isNetwork ? 'NETWORK' : 'OTHER');
        _phase = _Phase.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = isArabic(context);
    final theme = Theme.of(context);
    final isIn = s.isIn;
    final title = isIn
        ? tr(context, 'Confirm check-in', 'تأكيد تسجيل الحضور')
        : tr(context, 'Confirm check-out', 'تأكيد تسجيل الانصراف');
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              DateFormat('EEEE d MMM yyyy - HH:mm', ar ? 'ar' : 'en').format(_opened),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            ..._body(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    final ar = isArabic(context);
    switch (_phase) {
      case _Phase.locating:
        return [
          const SizedBox(height: 24),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 12),
          Center(child: Text(tr(context, 'Getting your location...', 'بنجيب موقعك...'))),
          const SizedBox(height: 24),
        ];
      case _Phase.locationFailed:
        return [
          _banner(context, Icons.location_off, _locationFailureText(context), error: true),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _locate,
            child: Text(tr(context, 'Try again', 'جرّب تاني')),
          ),
          if (_fail == LocationFailure.deniedForever ||
              _fail == LocationFailure.serviceOff)
            TextButton(
              onPressed: () =>
                  ref.read(staffLocationServiceProvider).openSettings(_fail!),
              child: Text(tr(context, 'Open settings', 'افتح الإعدادات')),
            ),
        ];
      case _Phase.ready:
      case _Phase.submitting:
        return _readyBody(context);
      case _Phase.done:
        return _doneBody(context);
      case _Phase.failed:
        final r = _result!;
        if (r.code == 'NETWORK') {
          return [
            _banner(
              context,
              Icons.wifi_off,
              tr(context, 'No connection. Nothing was recorded. Try again when you are online.',
                  'مفيش اتصال. مفيش حاجة اتسجلت. جرّب تاني لما النت يرجع.'),
              error: true,
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _confirm, child: Text(tr(context, 'Try again', 'جرّب تاني'))),
          ];
        }
        final msg = checkinErrorMessage(
          r.code,
          serverMessage: r.message ?? _errorText,
          distanceM: r.distanceM,
          branch: r.branch ?? s.shift?.placeName,
        );
        final extra = shouldShowServerText(r.code, r.message ?? _errorText)
            ? (r.message ?? _errorText)
            : null;
        return [
          _banner(context, Icons.error_outline, msg.of(ar), error: true),
          if (extra != null && extra != msg.of(ar)) ...[
            const SizedBox(height: 8),
            Text(extra, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr(context, 'Close', 'إغلاق')),
          ),
        ];
    }
  }

  List<Widget> _readyBody(BuildContext context) {
    final submitting = _phase == _Phase.submitting;
    final d = _distance;
    final acc = _pos?.accuracy;
    final sh = s.shift;
    final skew = s.serverTime == null
        ? 0
        : DateTime.now().difference(s.serverTime!).inMinutes.abs();
    return [
      if (skew >= 5)
        _banner(
          context,
          Icons.schedule,
          tr(
            context,
            'Your phone clock is $skew minutes off. The server time will be used.',
            'ساعة موبايلك مختلفة $skew دقيقة. هيتسجل بوقت السيرفر.',
          ),
        ),
      if (sh != null && sh.placeName.isNotEmpty)
        _row(Icons.store, tr(context, 'Branch', 'الفرع'), sh.placeName),
      if (d != null)
        _row(
          Icons.social_distance,
          tr(context, 'Distance to branch', 'المسافة للفرع'),
          '${d.round()} ${tr(context, 'm', 'متر')}'
              '${sh?.radius != null && sh!.radius! > 0 ? ' / ${sh.radius!.round()}' : ''}',
          bad: _outside,
        ),
      if (acc != null)
        _row(Icons.gps_fixed, tr(context, 'GPS accuracy', 'دقة الـGPS'),
            '${acc.round()} ${tr(context, 'm', 'متر')}'),
      if (_pos != null) _mapBox(context),
      if (_outside && !_remoteOut && s.isIn && !s.mayCheckinAnyBranch)
        _banner(
          context,
          Icons.warning_amber,
          tr(context, 'You are outside the branch area. The server may refuse this.',
              'إنت برّه نطاق الفرع. السيرفر ممكن يرفض.'),
        ),
      if (_remoteOut)
        _banner(
          context,
          Icons.directions_bike,
          tr(
            context,
            'You are away from the branch. This check-out will be recorded as a remote check-out.',
            'إنت بعيد عن الفرع. الانصراف ده هيتسجل كانصراف من برّه.',
          ),
        ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: submitting ? null : _confirm,
        icon: submitting
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(s.isIn ? Icons.login : Icons.logout),
        label: Text(
          s.isIn
              ? tr(context, 'Confirm check in', 'تأكيد الحضور')
              : _remoteOut
              ? tr(context, 'Confirm remote check out', 'تأكيد الانصراف من برّه')
              : tr(context, 'Confirm check out', 'تأكيد الانصراف'),
        ),
      ),
      TextButton(
        onPressed: submitting ? null : () => Navigator.of(context).pop(false),
        child: Text(tr(context, 'Cancel', 'إلغاء')),
      ),
    ];
  }

  List<Widget> _doneBody(BuildContext context) {
    final r = _result!;
    final asked = s.nextLogType;
    final stored = r.recordedLogType ?? asked;
    final converted = stored != asked;
    final title = stored == 'IN'
        ? tr(context, 'Checked in', 'تم تسجيل الحضور')
        : tr(context, 'Checked out', 'تم تسجيل الانصراف');
    return [
      _banner(context, Icons.check_circle, title, good: true),
      if (converted)
        _banner(
          context,
          Icons.info_outline,
          tr(
            context,
            'You pressed check out, but it was recorded as a check in (no open check-in was found).',
            'ضغطت انصراف بس اتسجّل حضور (مكانش فيه حضور مفتوح).',
          ),
        ),
      if (r.remote)
        _banner(context, Icons.directions_bike,
            tr(context, 'Recorded as a remote check-out.', 'اتسجّل انصراف من برّه.')),
      if ((r.clockSkewS ?? 0).abs() > 300)
        _banner(
          context,
          Icons.schedule,
          tr(context, 'Your phone clock is off. The server time was recorded.',
              'ساعة موبايلك مش مظبوطة. اتسجّل بوقت السيرفر.'),
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(tr(context, 'Done', 'تمام')),
      ),
    ];
  }

  String _locationFailureText(BuildContext context) => switch (_fail) {
    LocationFailure.denied => tr(context, 'Location permission is needed to check in or out.',
        'لازم تسمح بالموقع عشان تسجّل حضور أو انصراف.'),
    LocationFailure.deniedForever => tr(context, 'Location is blocked for this app. Allow it in settings.',
        'الموقع مقفول للتطبيق. اسمح بيه من الإعدادات.'),
    LocationFailure.serviceOff => tr(context, 'Turn on the phone location (GPS).', 'افتح الموقع (GPS) في الموبايل.'),
    LocationFailure.timeout => tr(context, 'Could not get a GPS fix in time. Go near a window and try again.',
        'معرفناش نمسك الـGPS في الوقت. قرّب من شباك وجرّب تاني.'),
    _ => tr(context, 'Could not get your location.', 'معرفناش نجيب موقعك.'),
  };

  Widget _row(IconData icon, String label, String value, {bool bad = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 18, color: bad ? Colors.red : null),
          const SizedBox(width: 8),
          Text('$label: '),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.w600, color: bad ? Colors.red : null),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner(BuildContext context, IconData icon, String text,
      {bool error = false, bool good = false}) {
    final cs = Theme.of(context).colorScheme;
    final bg = error
        ? cs.errorContainer
        : good
        ? Colors.green.shade50
        : cs.secondaryContainer;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: good ? Colors.green.shade800 : null),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Widget _mapBox(BuildContext context) {
    if (!ref.watch(staffMapEnabledProvider)) return const SizedBox.shrink();
    final p = _pos!;
    final me = LatLng(p.latitude, p.longitude);
    final sh = s.shift;
    final branch = (sh != null && sh.hasLocation) ? LatLng(sh.latitude!, sh.longitude!) : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 170,
          child: FlutterMap(
            options: MapOptions(
              initialCenter: branch == null
                  ? me
                  : LatLng((me.latitude + branch.latitude) / 2, (me.longitude + branch.longitude) / 2),
              initialZoom: 16,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
              initialCameraFit: branch == null
                  ? null
                  : CameraFit.coordinates(
                      coordinates: [me, branch],
                      padding: const EdgeInsets.all(36),
                      maxZoom: 18,
                    ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.orderjarz.staff',
              ),
              if (branch != null && (sh!.radius ?? 0) > 0)
                CircleLayer(circles: [
                  CircleMarker(
                    point: branch,
                    radius: sh.radius!,
                    useRadiusInMeter: true,
                    color: Colors.green.withValues(alpha: 0.15),
                    borderColor: Colors.green,
                    borderStrokeWidth: 2,
                  ),
                ]),
              MarkerLayer(markers: [
                if (branch != null)
                  Marker(point: branch, width: 36, height: 36,
                      child: const Icon(Icons.store, color: Colors.green, size: 30)),
                Marker(point: me, width: 36, height: 36,
                    child: const Icon(Icons.my_location, color: Colors.blue, size: 28)),
              ]),
              const RichAttributionWidget(
                attributions: [TextSourceAttribution('OpenStreetMap contributors')],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> showCheckinSheet(BuildContext context, CheckinState state) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    showDragHandle: true,
    builder: (_) => UncontrolledProviderScope(
      container: ProviderScope.containerOf(context),
      child: CheckinConfirmSheet(state: state),
    ),
  );
  return ok ?? false;
}
