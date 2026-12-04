import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../../../core/network/user_service.dart';
import '../../../../theme/pos_theme.dart';
import '../../../courier_alerts/data/courier_alert_models.dart';
import '../../../courier_alerts/presentation/courier_alert_labels.dart';
import '../../../geo/presentation/widgets/location_preview_map.dart';
import '../../data/fleet_repository.dart';
import '../../data/models/courier_tracking_models.dart';
import '../../state/courier_tracking_providers.dart';
import '../courier_tracking_labels.dart';
import '../fleet_labels.dart';
import '../widgets/courier_tracking_widgets.dart';
import '../widgets/fleet_message_panel.dart';

/// How far back the picker reaches: track points are purged after 120 days.
const int _kHistoryDays = 120;

/// Replay speeds offered (real seconds per playback second).
const List<int> _kSpeeds = [60, 300, 900, 1800];

/// Playback frame interval. 10 fps is smooth enough for a dot on a city map
/// and keeps the CPU cool on a shop tablet.
const Duration _kFrame = Duration(milliseconds: 100);

/// Everything the replay map should frame: the drawn path and the order pins.
List<LatLng> replayRouteExtent(CourierRoute route) => [
  ...route.pathForDrawing(),
  for (final order in route.orders)
    if (order.point != null) order.point!,
];

/// One courier's whole day on a map, with a scrubber and a timeline.
class CourierDayReplayScreen extends ConsumerStatefulWidget {
  const CourierDayReplayScreen({
    super.key,
    this.partyType,
    this.party,
    this.courierName,
    this.date,
    this.initialAt,
  });

  final String? partyType;
  final String? party;
  final String? courierName;

  /// Defaults to today.
  final DateTime? date;

  /// Scrub here once the day loads (an alert's time, say).
  final DateTime? initialAt;

  @override
  ConsumerState<CourierDayReplayScreen> createState() =>
      _CourierDayReplayScreenState();
}

class _CourierDayReplayScreenState extends ConsumerState<CourierDayReplayScreen>
    with WidgetsBindingObserver {
  late String? _partyType = _blankToNull(widget.partyType);
  late String? _party = _blankToNull(widget.party);
  late String? _name = _blankToNull(widget.courierName);
  late DateTime _date = fleetDateOnly(widget.date ?? DateTime.now());
  late DateTime? _pendingAt = widget.initialAt;

  /// The replay clock. A notifier, not state: it moves ten times a second
  /// and only the marker, the slider and the clock label need to follow it.
  final ValueNotifier<DateTime?> _cursor = ValueNotifier(null);

  /// Index of the timeline row at or before the cursor; changes rarely, so
  /// the list rebuilds only when the highlighted row moves.
  final ValueNotifier<int> _activeIndex = ValueNotifier(-1);

  final MapController _mapController = MapController();
  final ScrollController _timelineScroll = ScrollController();

  Timer? _playTimer;
  int _speed = _kSpeeds[1];

  CourierDayKey? _initializedFor;
  CourierRoute? _timelineFor;
  List<CourierTimelineEntry> _timeline = const [];

  static String? _blankToNull(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  CourierDayKey? get _key => (_partyType == null || _party == null)
      ? null
      : CourierDayKey(partyType: _partyType!, party: _party!, date: _date);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cursor.addListener(_syncActiveIndex);
  }

  /// Backgrounded: stop the 10 fps playback. It stays paused on return; the
  /// manager presses play again when they are looking.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _playTimer != null) _pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playTimer?.cancel();
    _cursor.removeListener(_syncActiveIndex);
    _cursor.dispose();
    _activeIndex.dispose();
    _mapController.dispose();
    _timelineScroll.dispose();
    super.dispose();
  }

  // ── replay clock ──────────────────────────────────────────────────────────

  void _syncActiveIndex() {
    final cursor = _cursor.value;
    var index = -1;
    if (cursor != null) {
      for (var i = 0; i < _timeline.length; i++) {
        if (_timeline[i].time.isAfter(cursor)) break;
        index = i;
      }
    }
    if (_activeIndex.value != index) _activeIndex.value = index;
  }

  void _togglePlay(CourierRoute route) {
    if (_playTimer != null) {
      _pause();
      return;
    }
    final first = route.firstTime, last = route.lastTime;
    if (first == null || last == null) return;
    // Pressing play at the end starts over.
    if (_cursor.value == null || !_cursor.value!.isBefore(last)) {
      _cursor.value = first;
    }
    _playTimer = Timer.periodic(_kFrame, (_) {
      final now = _cursor.value ?? first;
      final next = now.add(_kFrame * _speed);
      if (!next.isBefore(last)) {
        _cursor.value = last;
        _pause();
      } else {
        _cursor.value = next;
      }
    });
    setState(() {});
  }

  void _pause() {
    _playTimer?.cancel();
    _playTimer = null;
    if (mounted) setState(() {});
  }

  void _jumpTo(DateTime time, {LatLng? point, CourierRoute? route}) {
    _pause();
    _cursor.value = time;
    final target = point ?? route?.positionAt(time);
    if (target != null) {
      try {
        final zoom = math.max(_mapController.camera.zoom, 15.0);
        _mapController.move(target, zoom);
      } catch (_) {}
    }
  }

  /// First sight of a courier's day: put the clock somewhere useful.
  void _initializeFor(CourierDayKey key, CourierRoute route) {
    if (_initializedFor == key) return;
    _initializedFor = key;
    final first = route.firstTime, last = route.lastTime;
    var at = _pendingAt;
    _pendingAt = null;
    if (at != null && first != null && last != null) {
      if (at.isBefore(first)) at = first;
      if (at.isAfter(last)) at = last;
    }
    final target = at ?? first;
    // Deferred: this runs inside build, and the cursor's listeners are
    // widgets that must not be marked dirty mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _initializedFor != key) return;
      _cursor.value = target;
      if (at != null) {
        // Opened for a moment (an alert): centre on where they were then.
        final point = route.positionAt(at);
        if (point == null) return;
        try {
          _mapController.move(point, 16);
        } catch (_) {}
        return;
      }
      // A new courier or day: frame its whole route. The map's
      // initialCameraFit only applies on first layout, and the controller
      // outlives the map key, so a switch would otherwise keep the old view.
      _fitRoute(route);
    });
  }

  void _fitRoute(CourierRoute route) {
    final extent = replayRouteExtent(route);
    if (extent.isEmpty) return;
    try {
      if (extent.length == 1) {
        _mapController.move(extent.first, 15);
      } else {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(extent),
            padding: const EdgeInsets.all(40),
            maxZoom: 16,
          ),
        );
      }
    } catch (_) {
      // Not laid out yet; the map's initial fit stands.
    }
  }

  List<CourierTimelineEntry> _timelineOf(CourierRoute route) {
    if (!identical(_timelineFor, route)) {
      _timelineFor = route;
      _timeline = buildCourierTimeline(route);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveIndex());
    }
    return _timeline;
  }

  // ── pickers ───────────────────────────────────────────────────────────────

  void _changeDay(DateTime date) {
    _pause();
    setState(() {
      _date = fleetDateOnly(date);
      _initializedFor = null;
      _pendingAt = null;
      _cursor.value = null;
    });
  }

  void _changeCourier(CourierDaySummary courier) {
    _pause();
    setState(() {
      _partyType = courier.partyType;
      _party = courier.party;
      _name = courier.displayName;
      _initializedFor = null;
      _pendingAt = null;
      _cursor.value = null;
    });
  }

  Future<void> _pickDate() async {
    final today = fleetDateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: today.subtract(const Duration(days: _kHistoryDays)),
      lastDate: today,
    );
    if (picked != null && mounted) _changeDay(picked);
  }

  Future<void> _pickCourier() async {
    final picked = await showModalBottomSheet<CourierDaySummary>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CourierPickerSheet(date: _date, selectedParty: _party),
    );
    if (picked != null && mounted) _changeCourier(picked);
  }

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final canView = ref.watch(canViewLiveCourierMapProvider);

    return Scaffold(
      appBar: AppBar(
        // Opened by direct URL on web there is nothing to pop; go to the
        // live map instead of leaving the manager stranded.
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const BackButtonIcon(),
          onPressed: () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
            } else {
              GoRouter.maybeOf(context)?.go(AppRoutes.fleetMap);
            }
          },
        ),
        title: Text(labels.replayTitle),
      ),
      body: !canView
          ? FleetMessagePanel(
              icon: Icons.lock_outline,
              title: l10n.fleetForbiddenTitle,
              body: l10n.fleetForbiddenBody,
            )
          : Column(
              children: [
                _ReplayToolbar(
                  courierLabel: _courierLabel(),
                  date: _date,
                  onPickCourier: _pickCourier,
                  onPickDate: _pickDate,
                  onPreviousDay: () =>
                      _changeDay(_date.subtract(const Duration(days: 1))),
                  onNextDay: _date.isBefore(fleetDateOnly(DateTime.now()))
                      ? () => _changeDay(_date.add(const Duration(days: 1)))
                      : null,
                ),
                Expanded(child: _buildBody(context)),
              ],
            ),
    );
  }

  String? _courierLabel() {
    if (_name != null) return _name;
    final key = _key;
    if (key == null) return null;
    final route = ref.watch(courierRouteProvider(key)).valueOrNull;
    final fromRoute = route?.courierName ?? '';
    return fromRoute.isNotEmpty ? fromRoute : _party;
  }

  Widget _buildBody(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final key = _key;
    if (key == null) {
      return _CourierPrompt(date: _date, onPick: _changeCourier);
    }

    final async = ref.watch(courierRouteProvider(key));
    final route = async.valueOrNull;
    if (route == null) {
      final error = async.error;
      if (error != null) {
        if (error is FleetPermissionDeniedException) {
          return FleetMessagePanel(
            icon: Icons.lock_outline,
            title: l10n.fleetForbiddenTitle,
            body: l10n.fleetForbiddenBody,
          );
        }
        return FleetMessagePanel(
          icon: Icons.error_outline,
          iconColor: kTrackingBad,
          title: labels.loadDayFailed,
          body: context.userErrorMessage(error, fallback: l10n.commonError),
          onRetry: () => ref.invalidate(courierRouteProvider(key)),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    if (route.isEmpty) {
      return FleetMessagePanel(
        icon: Icons.location_off_outlined,
        iconColor: kFleetUnknownColor,
        title: labels.noTrackingTitle,
        body: labels.noTrackingBody,
        onRetry: () => ref.invalidate(courierRouteProvider(key)),
      );
    }

    _initializeFor(key, route);
    final timeline = _timelineOf(route);

    final totals = _ReplayTotals(route: route);
    final map = _ReplayMap(
      key: ValueKey(key),
      route: route,
      cursor: _cursor,
      controller: _mapController,
      tileProvider: ref.watch(locationTileProviderProvider),
      onJump: (time, point) => _jumpTo(time, point: point, route: route),
    );
    final scrubber = _Scrubber(
      route: route,
      cursor: _cursor,
      playing: _playTimer != null,
      speed: _speed,
      onTogglePlay: () => _togglePlay(route),
      onSeek: (time) {
        _pause();
        _cursor.value = time;
      },
      onSpeed: (speed) => setState(() => _speed = speed),
    );
    final list = _TimelineList(
      entries: timeline,
      route: route,
      activeIndex: _activeIndex,
      controller: _timelineScroll,
      onTap: (entry) => _jumpTo(entry.time, point: entry.point, route: route),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1000) {
          return Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(child: map),
                    scrubber,
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              SizedBox(
                width: 400,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                      child: totals,
                    ),
                    _TimelineHeader(count: timeline.length),
                    Expanded(child: list),
                  ],
                ),
              ),
            ],
          );
        }
        final mapHeight = (constraints.maxHeight * 0.40).clamp(200.0, 460.0);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: _ReplayTotals(route: route, compact: true),
            ),
            SizedBox(height: mapHeight, child: map),
            scrubber,
            _TimelineHeader(count: timeline.length),
            Expanded(child: list),
          ],
        );
      },
    );
  }
}

// ── toolbar ─────────────────────────────────────────────────────────────────

class _ReplayToolbar extends StatelessWidget {
  const _ReplayToolbar({
    required this.courierLabel,
    required this.date,
    required this.onPickCourier,
    required this.onPickDate,
    required this.onPreviousDay,
    required this.onNextDay,
  });

  final String? courierLabel;
  final DateTime date;
  final VoidCallback onPickCourier;
  final VoidCallback onPickDate;
  final VoidCallback onPreviousDay;
  final VoidCallback? onNextDay;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final name = courierLabel;

    // A full-width white band under the app bar (same surface, one hairline
    // below), so the pickers read as part of the header, not a floating box.
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: PosBrand.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: PosBrand.blush.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(22),
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: onPickCourier,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 10, 4),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: PosBrand.plum,
                        child: name == null || name.isEmpty
                            ? const Icon(
                                Icons.person_search_outlined,
                                size: 16,
                                color: Colors.white,
                              )
                            : Text(
                                name.characters.first.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          name ?? labels.chooseCourier,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: PosBrand.plum,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.expand_more,
                        size: 18,
                        color: PosBrand.plum,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: labels.previousDay,
            visualDensity: VisualDensity.compact,
            onPressed: onPreviousDay,
            icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
          ),
          // Sized to its text (capped), so the courier pill, not the date,
          // gets the spare width.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: TextButton(
              onPressed: onPickDate,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                foregroundColor: PosBrand.plum,
              ),
              child: Text(
                labels.dayShort(date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          IconButton(
            tooltip: labels.nextDay,
            visualDensity: VisualDensity.compact,
            onPressed: onNextDay,
            icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

// ── totals ──────────────────────────────────────────────────────────────────

class _ReplayTotals extends StatelessWidget {
  const _ReplayTotals({required this.route, this.compact = false});

  final CourierRoute route;

  /// Phone: four paired chips in a 2×2 grid that always fits the width.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final totals = route.totals;
    final delivered = route.orders.where((o) => o.isDelivered && !o.isFailed);
    final failed = route.orders.where((o) => o.isFailed);
    final first = route.firstTime, last = route.lastTime;
    if (compact) {
      final chips = [
        TrackingStat(
          label: labels.distance,
          value: labels.km(totals.distanceMeters),
          icon: Icons.route_outlined,
        ),
        TrackingStat(
          label: '${labels.moving} / ${labels.stopped}',
          value: labels.duration(Duration(seconds: totals.movingSeconds)),
          color: kTrackingGood,
          secondValue: labels.duration(
            Duration(seconds: totals.stationarySeconds),
          ),
          secondColor: kTrackingWarn,
          icon: Icons.two_wheeler,
        ),
        TrackingStat(
          label: '${labels.deliveredLabel} / ${labels.failedLabel}',
          value: '${delivered.length}',
          color: kTrackingGood,
          secondValue: '${failed.length}',
          secondColor: failed.isEmpty ? null : kTrackingBad,
          icon: Icons.check_circle_outline,
        ),
        TrackingStat(
          label: labels.pingSpan,
          value: first == null ? '—' : labels.clock(first),
          secondValue: last == null ? '—' : labels.clock(last),
          separator: ' – ',
          icon: Icons.schedule,
        ),
      ];
      return LayoutBuilder(
        builder: (context, constraints) {
          const gap = 8.0;
          final cell = (constraints.maxWidth - gap) / 2;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final chip in chips) SizedBox(width: cell, child: chip),
            ],
          );
        },
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        TrackingStat(
          label: labels.distance,
          value: labels.km(totals.distanceMeters),
          icon: Icons.route_outlined,
        ),
        TrackingStat(
          label: labels.moving,
          value: labels.duration(Duration(seconds: totals.movingSeconds)),
          icon: Icons.two_wheeler,
          color: kTrackingGood,
        ),
        TrackingStat(
          label: labels.stopped,
          value: labels.duration(Duration(seconds: totals.stationarySeconds)),
          icon: Icons.pause_circle_outline,
          color: kTrackingWarn,
        ),
        TrackingStat(
          label: labels.deliveredLabel,
          value: '${delivered.length}',
          icon: Icons.check_circle_outline,
          color: kTrackingGood,
        ),
        TrackingStat(
          label: labels.failedLabel,
          value: '${failed.length}',
          icon: Icons.cancel_outlined,
          color: failed.isEmpty ? null : kTrackingBad,
        ),
        TrackingStat(
          label: labels.firstPing,
          value: first == null ? '—' : labels.clock(first),
          icon: Icons.login,
        ),
        TrackingStat(
          label: labels.lastPing,
          value: last == null ? '—' : labels.clock(last),
          icon: Icons.logout,
        ),
      ],
    );
  }
}

// ── map ─────────────────────────────────────────────────────────────────────

class _ReplayMap extends StatelessWidget {
  const _ReplayMap({
    super.key,
    required this.route,
    required this.cursor,
    required this.controller,
    required this.tileProvider,
    required this.onJump,
  });

  final CourierRoute route;
  final ValueListenable<DateTime?> cursor;
  final MapController controller;
  final TileProvider? tileProvider;
  final void Function(DateTime time, LatLng? point) onJump;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final path = route.pathForDrawing();
    final orders = numberedRouteOrders(route.orders);
    final extent = replayRouteExtent(route);

    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: extent.isNotEmpty
            ? extent.first
            : const LatLng(30.05, 31.24),
        initialZoom: 13,
        minZoom: 4,
        maxZoom: 18,
        initialCameraFit: extent.length > 1
            ? CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(extent),
                padding: const EdgeInsets.all(40),
                maxZoom: 16,
              )
            : null,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.jarz.pos',
          maxZoom: 19,
          tileProvider: tileProvider,
        ),
        routePolylineLayer(path),
        routeStopsLayer(
          route.stops,
          onTap: (stop) {
            final start = stop.start;
            if (start != null) onJump(start, stop.point);
          },
        ),
        MarkerLayer(
          markers: [
            for (var i = 0; i < orders.length; i++)
              if (orders[i].point != null)
                Marker(
                  point: orders[i].point!,
                  width: 104,
                  height: 50,
                  alignment: Alignment.topCenter,
                  child: OrderPinMarker(
                    number: i + 1,
                    color: orderPinColor(
                      delivered: orders[i].isDelivered,
                      failed: orders[i].isFailed,
                    ),
                    caption: _orderCaption(labels, orders[i]),
                    captionIcon: orders[i].failedAt != null
                        ? Icons.close
                        : (orders[i].deliveredAt != null ? Icons.check : null),
                    onTap: () {
                      final order = orders[i];
                      final at =
                          order.deliveredAt ??
                          order.failedAt ??
                          order.arrivedAt ??
                          order.outAt;
                      if (at != null) onJump(at, order.point);
                    },
                  ),
                ),
          ],
        ),
        routeAnomaliesLayer(
          route.anomalies,
          onTap: (anomaly) {
            final at = anomaly.at;
            if (at != null) onJump(at, anomaly.point);
          },
        ),
        ValueListenableBuilder<DateTime?>(
          valueListenable: cursor,
          builder: (context, time, _) {
            final point = time == null ? null : route.positionAt(time);
            if (point == null) return const SizedBox.shrink();
            return MarkerLayer(
              markers: [
                Marker(
                  point: point,
                  width: 36,
                  height: 36,
                  child: const ReplayCourierMarker(),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  String? _orderCaption(CourierTrackingLabels labels, RouteOrder order) {
    final failed = order.failedAt;
    if (failed != null) return labels.clock(failed);
    final delivered = order.deliveredAt;
    if (delivered != null) return labels.clock(delivered);
    return null;
  }
}

// ── scrubber ────────────────────────────────────────────────────────────────

class _Scrubber extends StatelessWidget {
  const _Scrubber({
    required this.route,
    required this.cursor,
    required this.playing,
    required this.speed,
    required this.onTogglePlay,
    required this.onSeek,
    required this.onSpeed,
  });

  final CourierRoute route;
  final ValueListenable<DateTime?> cursor;
  final bool playing;
  final int speed;
  final VoidCallback onTogglePlay;
  final void Function(DateTime time) onSeek;
  final void Function(int speed) onSpeed;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final first = route.firstTime, last = route.lastTime;
    final canPlay = first != null && last != null && last.isAfter(first);

    return Container(
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
      child: Row(
        children: [
          IconButton.filledTonal(
            tooltip: playing ? labels.pause : labels.play,
            onPressed: canPlay ? onTogglePlay : null,
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
          Expanded(
            child: ValueListenableBuilder<DateTime?>(
              valueListenable: cursor,
              builder: (context, time, _) {
                if (!canPlay) {
                  return const Slider(value: 0, onChanged: null);
                }
                final span = last.difference(first).inSeconds.toDouble();
                final at = time ?? first;
                final value = at
                    .difference(first)
                    .inSeconds
                    .toDouble()
                    .clamp(0.0, span);
                return Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: value,
                        max: span,
                        onChanged: (v) =>
                            onSeek(first.add(Duration(seconds: v.round()))),
                      ),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text(
                        labels.clockWithSeconds(at),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: PosBrand.plum,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          PopupMenuButton<int>(
            tooltip: labels.speed,
            initialValue: speed,
            onSelected: onSpeed,
            itemBuilder: (_) => [
              for (final s in _kSpeeds)
                PopupMenuItem(value: s, child: Text('×$s')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(
                '×$speed',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── timeline ────────────────────────────────────────────────────────────────

class _TimelineHeader extends StatelessWidget {
  const _TimelineHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 6),
      child: Text(
        '${labels.timeline} ($count)',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w800,
          color: PosBrand.plum,
        ),
      ),
    );
  }
}

class _TimelineList extends StatelessWidget {
  const _TimelineList({
    required this.entries,
    required this.route,
    required this.activeIndex,
    required this.controller,
    required this.onTap,
  });

  final List<CourierTimelineEntry> entries;
  final CourierRoute route;
  final ValueListenable<int> activeIndex;
  final ScrollController controller;
  final void Function(CourierTimelineEntry entry) onTap;

  @override
  Widget build(BuildContext context) {
    final numbers = <String, int>{
      for (final (i, order) in numberedRouteOrders(route.orders).indexed)
        order.invoice: i + 1,
    };
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: entries.length,
      itemBuilder: (context, index) => ValueListenableBuilder<int>(
        valueListenable: activeIndex,
        builder: (context, active, _) => _TimelineTile(
          entry: entries[index],
          orderNumber: numbers[entries[index].order?.invoice],
          isActive: index == active,
          isLast: index == entries.length - 1,
          onTap: () => onTap(entries[index]),
        ),
      ),
    );
  }
}

class _TimelineTile extends StatelessWidget {
  const _TimelineTile({
    required this.entry,
    required this.orderNumber,
    required this.isActive,
    required this.isLast,
    required this.onTap,
  });

  final CourierTimelineEntry entry;
  final int? orderNumber;
  final bool isActive;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final (icon, color, title, subtitle) = _describe(labels, l10n);

    return Material(
      color: isActive
          ? PosBrand.blush.withValues(alpha: 0.6)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 64,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12, top: 12),
                  child: Text(
                    labels.clock(entry.time),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 32,
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(color: color, width: 1.5),
                      ),
                      child: Icon(icon, size: 13, color: color),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(width: 2, color: PosBrand.line),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: 10,
                    bottom: 12,
                    end: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  (IconData, Color, String, String?) _describe(
    CourierTrackingLabels labels,
    AppLocalizations l10n,
  ) {
    switch (entry.kind) {
      case CourierTimelineKind.firstPing:
        return (Icons.play_arrow, PosBrand.plum, labels.firstPing, null);
      case CourierTimelineKind.lastPing:
        return (Icons.stop, PosBrand.plum, labels.lastPing, null);
      case CourierTimelineKind.stop:
        final stop = entry.stop!;
        final end = stop.end;
        final range = end == null
            ? null
            : '${labels.clock(entry.time)} – ${labels.clock(end)}';
        final title = stop.ongoing
            ? '${labels.stopTitle(stop)} · ${labels.stillThere}'
            : labels.stopTitle(stop);
        return (
          stopKindIcon(stop.kind),
          stopKindColor(stop.kind),
          title,
          range,
        );
      case CourierTimelineKind.event:
        final event = entry.event!;
        return (
          Icons.flag_outlined,
          kFleetUnknownColor,
          labels.eventType(event.type),
          event.invoice,
        );
      case CourierTimelineKind.orderStage:
        final order = entry.order!;
        final stage = entry.stage!;
        final who = order.customer.isNotEmpty ? order.customer : order.invoice;
        final number = orderNumber == null ? '' : '#$orderNumber · ';
        final (icon, color) = switch (stage) {
          OrderStage.out => (Icons.local_shipping_outlined, PosBrand.plum),
          OrderStage.arrived => (Icons.place_outlined, kTrackingCustomer),
          OrderStage.delivered => (Icons.check, kTrackingGood),
          OrderStage.failed => (Icons.close, kTrackingBad),
        };
        return (icon, color, labels.stage(stage), '$number$who');
      case CourierTimelineKind.alert:
        final anomaly = entry.anomaly!;
        final severity = parseCourierAlertSeverity(anomaly.severity);
        return (
          Icons.warning_amber_rounded,
          courierAlertSeverityColor(severity),
          courierAlertTypeLabel(l10n, anomaly.type),
          anomaly.details ?? anomaly.invoice,
        );
    }
  }
}

// ── courier picking ─────────────────────────────────────────────────────────

/// Shown before a courier is chosen: the day's couriers, ready to tap.
class _CourierPrompt extends ConsumerWidget {
  const _CourierPrompt({required this.date, required this.onPick});

  final DateTime date;
  final void Function(CourierDaySummary courier) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            labels.chooseCourierPrompt,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        Expanded(
          child: _CourierChoices(date: date, onPick: onPick),
        ),
      ],
    );
  }
}

class _CourierPickerSheet extends StatelessWidget {
  const _CourierPickerSheet({required this.date, this.selectedParty});

  final DateTime date;
  final String? selectedParty;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                labels.chooseCourier,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Expanded(
              child: _CourierChoices(
                date: date,
                selectedParty: selectedParty,
                onPick: (courier) => Navigator.of(context).pop(courier),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CourierChoices extends ConsumerWidget {
  const _CourierChoices({
    required this.date,
    required this.onPick,
    this.selectedParty,
  });

  final DateTime date;
  final String? selectedParty;
  final void Function(CourierDaySummary courier) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final async = ref.watch(courierDaySummaryProvider(fleetDateOnly(date)));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => FleetMessagePanel(
        icon: Icons.error_outline,
        iconColor: kTrackingBad,
        title: labels.loadDayFailed,
        body: context.userErrorMessage(error, fallback: l10n.commonError),
        onRetry: () =>
            ref.invalidate(courierDaySummaryProvider(fleetDateOnly(date))),
      ),
      data: (rows) {
        final choices = rows.where((r) => r.canReplay).toList();
        if (choices.isEmpty) {
          return FleetMessagePanel(
            icon: Icons.local_shipping_outlined,
            title: labels.noCouriersForDay,
            body: labels.day(date),
          );
        }
        return ListView.separated(
          itemCount: choices.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 16),
          itemBuilder: (context, index) {
            final row = choices[index];
            final selected = row.party == selectedParty;
            return ListTile(
              selected: selected,
              leading: CircleAvatar(
                backgroundColor: PosBrand.blush,
                child: Text(
                  row.displayName.characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: PosBrand.berryDeep,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Text(row.displayName),
              subtitle: Text(
                '${labels.delivered(row.delivered)} · '
                '${labels.failed(row.failed)} · '
                '${labels.km(row.distanceMeters)}',
              ),
              trailing: selected ? const Icon(Icons.check) : null,
              onTap: () => onPick(row),
            );
          },
        );
      },
    );
  }
}
