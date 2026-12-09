import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../geo/presentation/widgets/location_preview_map.dart';
import '../data/courier_alert_models.dart';
import '../data/courier_alerts_repository.dart';
import 'courier_alert_location_labels.dart';

/// Compact map for an alert that proposes a new customer location: the saved
/// pin versus where the courier delivered, the distance, the pin's source and
/// the button that applies the delivery spot (after a confirmation).
///
/// Only built for alerts with [CourierAlert.canApplyLocation]. [onApplied] runs
/// after the server accepted the change so the sheet can close and the list
/// refresh; a refusal shows the server's text as-is under the button.
class CourierAlertLocationCard extends ConsumerStatefulWidget {
  const CourierAlertLocationCard({
    super.key,
    required this.alert,
    required this.onApplied,
    required this.errorText,
  });

  final CourierAlert alert;
  final VoidCallback onApplied;

  /// Turns a thrown error into the sentence shown to the manager.
  final String Function(Object error) errorText;

  @override
  ConsumerState<CourierAlertLocationCard> createState() =>
      _CourierAlertLocationCardState();
}

class _CourierAlertLocationCardState
    extends ConsumerState<CourierAlertLocationCard> {
  bool _busy = false;
  String? _error;

  Future<void> _apply() async {
    final labels = CourierAlertLocationLabels.of(context);
    final alert = widget.alert;
    final target = alert.address ?? alert.invoice ?? alert.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(labels.confirmTitle),
        content: Text(labels.confirmBody(target)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(labels.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(labels.confirmAction),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(courierAlertsRepositoryProvider)
          .applyLocation(name: alert.name);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(labels.applied)));
      widget.onApplied();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = widget.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final alert = widget.alert;
    final labels = CourierAlertLocationLabels.of(context);
    final theme = Theme.of(context);
    final spot = LatLng(alert.latitude!, alert.longitude!);
    final pin = alert.hasPin
        ? LatLng(alert.pinLatitude!, alert.pinLongitude!)
        : null;
    final meters = alert.distanceMeters;
    final info = <String>[
      if (meters != null) labels.distance(meters),
      if (alert.accuracyM != null) labels.accuracy(alert.accuracyM!),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 180,
            child: FlutterMap(
              options: MapOptions(
                initialCenter: spot,
                initialZoom: 16,
                minZoom: 4,
                maxZoom: 18,
                initialCameraFit: pin == null || pin == spot
                    ? null
                    : CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints([pin, spot]),
                        padding: const EdgeInsets.all(40),
                        maxZoom: 17,
                      ),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.jarz.pos',
                  maxZoom: 19,
                  tileProvider: ref.watch(locationTileProviderProvider),
                ),
                if (pin != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [pin, spot],
                        strokeWidth: 3,
                        color: theme.colorScheme.error,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (pin != null)
                      Marker(
                        point: pin,
                        width: 36,
                        height: 36,
                        alignment: Alignment.topCenter,
                        child: Icon(
                          Icons.location_on,
                          size: 32,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    Marker(
                      point: spot,
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.my_location,
                        size: 28,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            _Legend(
              icon: Icons.location_on,
              color: theme.colorScheme.primary,
              text: pin == null ? labels.noSavedPin : labels.savedPin,
            ),
            _Legend(
              icon: Icons.my_location,
              color: theme.colorScheme.error,
              text: labels.deliverySpot,
            ),
          ],
        ),
        if (info.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              info.join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (pin != null)
          Text(
            labels.pinSource(alert.pinSource),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _busy ? null : _apply,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_circle_outline, size: 18),
          label: Text(labels.useAsNewLocation),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Text(text, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
