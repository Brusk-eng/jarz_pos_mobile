import 'package:jarz_pos/src/core/localization/user_error_message.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/network/user_service.dart';
import '../../../../core/router.dart';
import '../../../../core/widgets/app_drawer.dart';
import '../../../geo/presentation/widgets/location_preview_map.dart';
import '../../data/models/courier_tracking_models.dart';
import '../../data/models/fleet_models.dart';
import '../../state/courier_tracking_providers.dart';
import '../../state/fleet_providers.dart';
import '../courier_tracking_routes.dart';
import '../fleet_labels.dart';
import '../widgets/courier_live_panels.dart';
import '../widgets/courier_tracking_widgets.dart';
import '../widgets/fleet_header.dart';
import '../widgets/fleet_map.dart';
import '../widgets/fleet_message_panel.dart';

/// How often the age labels are recomputed.
///
/// Deliberately independent of the poll: if the network dies, the dots must
/// still march from fresh to stale on their own. Freezing a green dot at
/// "1 min ago" because the last refresh failed is exactly the lie this screen
/// exists to prevent.
const Duration _kTickInterval = Duration(seconds: 10);

/// From this width the courier list sits beside the map instead of in a
/// bottom sheet over it (tablets, desktop web).
const double _kSidePanelBreakpoint = 900;

/// Dispatcher view of where every working courier is right now.
class FleetMapScreen extends ConsumerStatefulWidget {
  const FleetMapScreen({super.key});

  @override
  ConsumerState<FleetMapScreen> createState() => _FleetMapScreenState();
}

class _FleetMapScreenState extends ConsumerState<FleetMapScreen>
    with RouteAware, WidgetsBindingObserver {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  /// Selection is held by id, not by object: every poll produces fresh
  /// [CourierPosition] instances, and pinning the object would freeze the
  /// sheet's age at whatever it was when the marker was tapped.
  String? _selectedId;

  final MapController _mapController = MapController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  /// Re-reads the selected courier's path every minute while selected.
  Timer? _routeTimer;

  /// The selection the camera was last framed for, so a poll does not keep
  /// yanking the map back while the manager pans around.
  String? _framedFor;

  /// The latest courier list, for the route timer (which has no build).
  List<CourierPosition> _lastCouriers = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _routeTimer?.cancel();
    _sheetController.dispose();
    _mapController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    try {
      routeObserver.unsubscribe(this);
    } catch (_) {}
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(_kTickInterval, (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  void _setActive(bool active) {
    if (active) {
      setState(() => _now = DateTime.now());
      _startTicker();
      if (_selectedId != null) _startRouteTimer();
    } else {
      _ticker?.cancel();
      _ticker = null;
      _routeTimer?.cancel();
      _routeTimer = null;
    }
    // `read` on purpose: this fires from lifecycle callbacks, not from build.
    ref.read(fleetControllerProvider.notifier).setActive(active);
  }

  // Covered by another route → stop polling and ticking.
  @override
  void didPushNext() => _setActive(false);

  @override
  void didPopNext() => _setActive(true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setActive(state == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canView = ref.watch(canViewLiveCourierMapProvider);
    final state = ref.watch(fleetControllerProvider);

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: Text(l10n.fleetTitle),
        actions: [
          if (canView && !state.isPermissionDenied)
            IconButton(
              tooltip: l10n.fleetRefreshTooltip,
              icon: const Icon(Icons.refresh),
              onPressed: () =>
                  ref.read(fleetControllerProvider.notifier).refresh(),
            ),
        ],
      ),
      body: _buildBody(context, state, canView: canView),
    );
  }

  Widget _buildBody(
    BuildContext context,
    FleetState state, {
    required bool canView,
  }) {
    final l10n = context.l10n;

    // Role gate mirrors `ROLES.COURIER_MAP_VIEWER` (the drawer uses the same
    // provider). The 403 branch below still exists because the client's role set can only ever approximate it.
    if (!canView || state.isPermissionDenied) {
      return FleetMessagePanel(
        icon: Icons.lock_outline,
        title: l10n.fleetForbiddenTitle,
        body: l10n.fleetForbiddenBody,
      );
    }

    final snapshot = state.snapshot;

    if (snapshot == null) {
      if (state.error != null) {
        return FleetMessagePanel(
          icon: Icons.error_outline,
          iconColor: fleetFreshnessColor(FleetFreshness.stale),
          title: l10n.fleetErrorTitle,
          body: context.userErrorMessage(
            state.error!,
            fallback: l10n.commonError,
          ),
          onRetry: () => ref.read(fleetControllerProvider.notifier).refresh(),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        FleetStatusBar(
          snapshot: snapshot,
          now: _now,
          isRefreshing: state.isRefreshing,
          refreshFailed: state.isShowingStaleAfterFailure,
        ),
        FleetLegend(ttl: snapshot.ttl),
        Expanded(child: _buildContent(context, snapshot)),
      ],
    );
  }

  Widget _buildContent(BuildContext context, FleetSnapshot snapshot) {
    final l10n = context.l10n;
    final emptyReason = snapshot.emptyReason;

    if (emptyReason == FleetEmptyReason.noCouriers) {
      // Nobody is reporting at all — a staffing/shift question.
      return FleetMessagePanel(
        icon: Icons.local_shipping_outlined,
        title: l10n.fleetEmptyNoCouriersTitle,
        body: l10n.fleetEmptyNoCouriersBody,
        onRetry: () => ref.read(fleetControllerProvider.notifier).refresh(),
      );
    }

    final couriers = snapshot.couriers;
    _lastCouriers = couriers;
    final located = snapshot.located;
    final unlocated = snapshot.unlocated;
    final selected = _selectedCourier(couriers);
    final routeKey = selected == null ? null : _routeKeyFor(selected);
    final AsyncValue<CourierRoute>? route = routeKey == null
        ? null
        : ref.watch(courierRouteProvider(routeKey));
    final routeData = route?.valueOrNull;

    if (selected != null && routeData != null) {
      _frameRouteOnce(selected, routeData);
    }

    final map = Stack(
      children: [
        FleetMap(
          couriers: located,
          now: _now,
          selectedId: _selectedId,
          mapController: _mapController,
          tileProvider: ref.watch(locationTileProviderProvider),
          onMarkerTap: _select,
          underlays: selected == null
              ? const []
              : _selectionLayers(selected, routeData),
        ),
        // Couriers are known but none can be placed — a device/permission
        // question. Said over the map rather than instead of it, because the
        // list below still shows each of them, with their orders.
        if (emptyReason == FleetEmptyReason.noPositions)
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: _NoPositionsNotice(
              title: l10n.fleetEmptyNoPositionsTitle,
              names: l10n.fleetEmptyNoPositionsNames(
                unlocated
                    .map((courier) => courier.displayName)
                    .where((name) => name.isNotEmpty)
                    .join('، '),
              ),
            ),
          ),
      ],
    );

    Widget panel({ScrollController? controller, Widget? header}) {
      if (selected != null) {
        return CourierDetailPanel(
          courier: selected,
          now: _now,
          route: route,
          scrollController: controller,
          header: header,
          onClose: _clearSelection,
          onReplay: selected.canLoadRoute
              ? () => openCourierDayReplay(
                  context,
                  partyType: selected.partyType,
                  party: selected.party,
                  date: DateTime.now(),
                  name: selected.displayName,
                )
              : null,
          onOrderTap: (order) {
            final point = order.point;
            if (point != null) _moveTo(point, zoom: 16);
          },
        );
      }
      return CourierListPanel(
        couriers: couriers,
        now: _now,
        onSelect: _select,
        scrollController: controller,
        header: header,
      );
    }

    return Column(
      children: [
        if (unlocated.isNotEmpty && emptyReason == null)
          FleetUnlocatedBanner(couriers: unlocated),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= _kSidePanelBreakpoint) {
                return Row(
                  children: [
                    SizedBox(
                      width: 380,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: panel(header: const SizedBox(height: 8)),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: map),
                  ],
                );
              }
              return Stack(
                children: [
                  Positioned.fill(child: map),
                  DraggableScrollableSheet(
                    controller: _sheetController,
                    initialChildSize: 0.34,
                    minChildSize: 0.12,
                    maxChildSize: 0.9,
                    snap: true,
                    snapSizes: const [0.34, 0.6],
                    builder: (context, controller) => Material(
                      elevation: 8,
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: panel(
                        controller: controller,
                        header: const SheetHandle(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// Path, stops, numbered order pins, and (for a courier with no live fix)
  /// the last place the path saw them.
  List<Widget> _selectionLayers(
    CourierPosition courier,
    CourierRoute? route,
  ) {
    final path = route?.pathForDrawing() ?? const <LatLng>[];
    final lastKnown = courier.point == null && path.isNotEmpty
        ? path.last
        : null;
    return [
      if (path.length > 1) routePolylineLayer(path),
      if (route != null && route.stops.isNotEmpty) routeStopsLayer(route.stops),
      MarkerLayer(
        markers: [
          for (var i = 0; i < courier.orders.length; i++)
            if (courier.orders[i].point != null)
              Marker(
                point: courier.orders[i].point!,
                width: 30,
                height: 30,
                child: OrderPinMarker(
                  number: i + 1,
                  color: orderPinColor(delivered: false, failed: false),
                ),
              ),
          if (lastKnown != null)
            Marker(
              point: lastKnown,
              width: 30,
              height: 30,
              child: const Opacity(
                opacity: 0.55,
                child: ReplayCourierMarker(),
              ),
            ),
        ],
      ),
    ];
  }

  CourierDayKey? _routeKeyFor(CourierPosition courier) {
    if (!courier.canLoadRoute) return null;
    return CourierDayKey(
      partyType: courier.partyType!,
      party: courier.party!,
      date: DateTime.now(),
    );
  }

  void _select(CourierPosition courier) {
    setState(() {
      _selectedId = courier.id;
      _framedFor = null;
    });
    _frameCourier(courier);
    _startRouteTimer();
    if (_sheetController.isAttached && _sheetController.size < 0.45) {
      _sheetController.animateTo(
        0.45,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _clearSelection() {
    _routeTimer?.cancel();
    _routeTimer = null;
    setState(() {
      _selectedId = null;
      _framedFor = null;
    });
  }

  void _startRouteTimer() {
    _routeTimer?.cancel();
    _routeTimer = Timer.periodic(kSelectedRouteRefresh, (_) {
      if (!mounted) return;
      final selected = _selectedCourier(_lastCouriers);
      final key = selected == null ? null : _routeKeyFor(selected);
      if (key != null) ref.invalidate(courierRouteProvider(key));
    });
  }

  /// Frames the courier and the pins of the orders they carry.
  void _frameCourier(CourierPosition courier) {
    final points = [
      if (courier.point != null) courier.point!,
      for (final order in courier.orders)
        if (order.point != null) order.point!,
    ];
    if (points.isEmpty) return; // the route will frame it once it lands
    _framedFor = courier.id;
    _fit(points);
  }

  /// A courier with nothing live to frame is framed on today's path instead.
  void _frameRouteOnce(CourierPosition courier, CourierRoute route) {
    if (_framedFor == courier.id || route.points.isEmpty) return;
    _framedFor = courier.id;
    final points = [
      route.points.last.point,
      for (final order in courier.orders)
        if (order.point != null) order.point!,
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fit(points);
    });
  }

  void _fit(List<LatLng> points) {
    try {
      if (points.length == 1) {
        _moveTo(points.first, zoom: 15);
        return;
      }
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.fromLTRB(56, 56, 56, 160),
          maxZoom: 16,
        ),
      );
    } catch (_) {
      // The map is not laid out yet; the initial camera stands.
    }
  }

  void _moveTo(LatLng point, {double zoom = 15}) {
    try {
      final current = _mapController.camera.zoom;
      _mapController.move(point, current > zoom ? current : zoom);
    } catch (_) {
      // Not laid out yet.
    }
  }

  /// Re-resolves the selection against the latest poll. A courier who loses
  /// their fix stays selected: the list still holds them, and their path and
  /// orders are exactly what a manager wants to see then.
  CourierPosition? _selectedCourier(List<CourierPosition> couriers) {
    final id = _selectedId;
    if (id == null) return null;
    for (final courier in couriers) {
      if (courier.id == id) return courier;
    }
    return null;
  }
}

/// Compact "nobody can be placed" card shown over the map.
class _NoPositionsNotice extends StatelessWidget {
  const _NoPositionsNotice({required this.title, required this.names});

  final String title;
  final String names;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 3,
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.place, size: 20, color: kFleetUnknownColor),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (names.trim().isNotEmpty)
                    Text(names, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
