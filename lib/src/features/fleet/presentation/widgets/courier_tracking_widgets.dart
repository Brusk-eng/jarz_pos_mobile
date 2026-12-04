import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../theme/pos_theme.dart';
import '../../data/models/courier_tracking_models.dart';
import '../courier_tracking_labels.dart';
import '../fleet_labels.dart';

// ── colours ─────────────────────────────────────────────────────────────────

/// Delivered / moving — the same green the freshness legend uses.
const Color kTrackingGood = Color(0xFF2E7D32);

/// Failed / alert red.
const Color kTrackingBad = Color(0xFFC62828);

/// Stopped (not at a known place) — amber.
const Color kTrackingWarn = Color(0xFFB45F06);

/// At a customer — teal, distinct from both the brand plum and the greens.
const Color kTrackingCustomer = Color(0xFF00796B);

Color courierStatusColor(CourierLiveStatus status) => switch (status) {
  CourierLiveStatus.moving => kTrackingGood,
  CourierLiveStatus.stopped => kTrackingWarn,
  CourierLiveStatus.atBranch => PosBrand.plum,
  CourierLiveStatus.atCustomer => kTrackingCustomer,
  CourierLiveStatus.offline => kFleetUnknownColor,
};

IconData courierStatusIcon(CourierLiveStatus status) => switch (status) {
  CourierLiveStatus.moving => Icons.two_wheeler,
  CourierLiveStatus.stopped => Icons.pause_circle_outline,
  CourierLiveStatus.atBranch => Icons.storefront_outlined,
  CourierLiveStatus.atCustomer => Icons.home_outlined,
  CourierLiveStatus.offline => Icons.cloud_off_outlined,
};

Color stopKindColor(RouteStopKind kind) => switch (kind) {
  RouteStopKind.branch => PosBrand.plum,
  RouteStopKind.customer => kTrackingCustomer,
  RouteStopKind.other => PosBrand.gold,
};

IconData stopKindIcon(RouteStopKind kind) => switch (kind) {
  RouteStopKind.branch => Icons.storefront,
  RouteStopKind.customer => Icons.home,
  RouteStopKind.other => Icons.pause,
};

Color orderPinColor({required bool delivered, required bool failed}) {
  if (failed) return kTrackingBad;
  if (delivered) return kTrackingGood;
  return PosBrand.berryDeep;
}

// ── chips & tiles ───────────────────────────────────────────────────────────

/// Soft pill: tinted fill, coloured text, icon. Calm but unmistakable.
class TrackingPill extends StatelessWidget {
  const TrackingPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Status chip for a live courier.
class CourierStatusChip extends StatelessWidget {
  const CourierStatusChip({super.key, required this.status, this.since});

  final CourierLiveStatus status;
  final Duration? since;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    // Only stopped / offline carry a duration: "moving 14m" is noise.
    final showSince =
        status == CourierLiveStatus.stopped ||
        status == CourierLiveStatus.offline;
    return TrackingPill(
      label: labels.status(status, since: showSince ? since : null),
      color: courierStatusColor(status),
      icon: courierStatusIcon(status),
    );
  }
}

/// A label over a value, for header totals.
class TrackingStat extends StatelessWidget {
  const TrackingStat({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.icon,
    this.secondValue,
    this.secondColor,
    this.separator = ' / ',
  });

  final String label;
  final String value;
  final Color? color;
  final IconData? icon;

  /// A paired figure shown after [value] ("1h 25m / 35m"), each in its own
  /// colour, so two related totals share one chip on a phone.
  final String? secondValue;
  final Color? secondColor;
  final String separator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosBrand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: theme.colorScheme.outline),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color ?? theme.colorScheme.onSurface,
                ),
              ),
              if (secondValue != null) ...[
                Text(
                  separator,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                Text(
                  secondValue!,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: secondColor ?? theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ── map markers ─────────────────────────────────────────────────────────────

/// Small round badge marking a stop on the path.
class RouteStopMarker extends StatelessWidget {
  const RouteStopMarker({super.key, required this.kind, this.onTap});

  final RouteStopKind kind;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = stopKindColor(kind);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
        ),
        alignment: Alignment.center,
        child: Icon(stopKindIcon(kind), size: 13, color: color),
      ),
    );
  }
}

/// Numbered order pin; optionally carries a delivered-at caption.
class OrderPinMarker extends StatelessWidget {
  const OrderPinMarker({
    super.key,
    required this.number,
    required this.color,
    this.caption,
    this.captionIcon,
    this.onTap,
  });

  final int number;
  final Color color;
  final String? caption;

  /// Drawn before [caption] (delivered tick / failed cross). An icon rather
  /// than a ✓ glyph, which the app's fonts do not all carry.
  final IconData? captionIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (caption != null)
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (captionIcon != null) ...[
                    Icon(captionIcon, size: 11, color: color),
                    const SizedBox(width: 2),
                  ],
                  Flexible(
                    child: Text(
                      caption!,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 3),
              ],
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Warning badge for an alert raised at a place.
class AnomalyMarker extends StatelessWidget {
  const AnomalyMarker({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          color: kTrackingBad,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 3)],
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.priority_high_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// The replayed courier: a plum disc with a scooter.
class ReplayCourierMarker extends StatelessWidget {
  const ReplayCourierMarker({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: PosBrand.plum,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
      ),
      alignment: Alignment.center,
      child: const Icon(Icons.two_wheeler, size: 18, color: Colors.white),
    );
  }
}

// ── layers ──────────────────────────────────────────────────────────────────

/// The day's path as a calm plum line with a white casing, so it reads on
/// both light streets and dark parks.
Widget routePolylineLayer(List<LatLng> path) {
  if (path.length < 2) return const SizedBox.shrink();
  return PolylineLayer(
    polylines: [
      Polyline(
        points: path,
        strokeWidth: 4,
        color: PosBrand.plum.withValues(alpha: 0.85),
        borderStrokeWidth: 1.5,
        borderColor: Colors.white.withValues(alpha: 0.9),
      ),
    ],
  );
}

/// Stop markers for every located stop.
Widget routeStopsLayer(
  List<RouteStop> stops, {
  void Function(RouteStop stop)? onTap,
}) {
  return MarkerLayer(
    markers: [
      for (final stop in stops)
        if (stop.point != null)
          Marker(
            point: stop.point!,
            width: 24,
            height: 24,
            child: RouteStopMarker(
              kind: stop.kind,
              onTap: onTap == null ? null : () => onTap(stop),
            ),
          ),
    ],
  );
}

/// Alert markers for every located alert.
Widget routeAnomaliesLayer(
  List<RouteAnomaly> anomalies, {
  void Function(RouteAnomaly anomaly)? onTap,
}) {
  return MarkerLayer(
    markers: [
      for (final anomaly in anomalies)
        if (anomaly.point != null)
          Marker(
            point: anomaly.point!,
            width: 24,
            height: 24,
            child: AnomalyMarker(
              onTap: onTap == null ? null : () => onTap(anomaly),
            ),
          ),
    ],
  );
}

/// Orders the day's route carried, numbered in the order they went out.
List<RouteOrder> numberedRouteOrders(List<RouteOrder> orders) {
  final indexed = orders.asMap().entries.toList()
    ..sort((x, y) {
      final a = x.value.outAt, b = y.value.outAt;
      if (a == null && b == null) return x.key.compareTo(y.key);
      if (a == null) return 1;
      if (b == null) return -1;
      final c = a.compareTo(b);
      return c != 0 ? c : x.key.compareTo(y.key);
    });
  return [for (final e in indexed) e.value];
}
