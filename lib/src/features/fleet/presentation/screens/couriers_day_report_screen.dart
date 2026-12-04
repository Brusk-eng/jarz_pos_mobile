import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../../../core/network/user_service.dart';
import '../../../../core/widgets/app_drawer.dart';
import '../../../../theme/pos_theme.dart';
import '../../../courier_alerts/presentation/courier_alert_labels.dart';
import '../../data/fleet_repository.dart';
import '../../data/models/courier_tracking_models.dart';
import '../../state/courier_tracking_providers.dart';
import '../courier_tracking_labels.dart';
import '../courier_tracking_routes.dart';
import '../widgets/courier_tracking_widgets.dart';
import '../widgets/fleet_message_panel.dart';

/// One card per courier for a day: orders, distance, hours, alerts.
class CouriersDayReportScreen extends ConsumerStatefulWidget {
  const CouriersDayReportScreen({super.key, this.initialDate});

  /// Defaults to today.
  final DateTime? initialDate;

  @override
  ConsumerState<CouriersDayReportScreen> createState() =>
      _CouriersDayReportScreenState();
}

class _CouriersDayReportScreenState
    extends ConsumerState<CouriersDayReportScreen> {
  late DateTime _date = fleetDateOnly(widget.initialDate ?? DateTime.now());

  bool get _isToday => _date == fleetDateOnly(DateTime.now());

  void _setDate(DateTime date) => setState(() => _date = fleetDateOnly(date));

  Future<void> _pickDate() async {
    final today = fleetDateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: today.subtract(const Duration(days: 120)),
      lastDate: today,
    );
    if (picked != null && mounted) _setDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final canView = ref.watch(canViewLiveCourierMapProvider);

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: Text(labels.reportTitle),
        actions: [
          if (canView)
            IconButton(
              tooltip: l10n.fleetRefreshTooltip,
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(courierDaySummaryProvider(_date)),
            ),
        ],
      ),
      body: !canView
          ? FleetMessagePanel(
              icon: Icons.lock_outline,
              title: l10n.fleetForbiddenTitle,
              body: l10n.fleetForbiddenBody,
            )
          : Column(
              children: [
                _DateBar(
                  date: _date,
                  onPrevious: () =>
                      _setDate(_date.subtract(const Duration(days: 1))),
                  onNext: _isToday
                      ? null
                      : () => _setDate(_date.add(const Duration(days: 1))),
                  onPick: _pickDate,
                ),
                const Divider(height: 1),
                Expanded(child: _buildBody(context)),
              ],
            ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final provider = courierDaySummaryProvider(_date);
    final async = ref.watch(provider);

    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) {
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
          onRetry: () => ref.invalidate(provider),
        );
      },
      data: (rows) {
        if (rows.isEmpty) {
          return FleetMessagePanel(
            icon: Icons.local_shipping_outlined,
            title: labels.noCouriersForDay,
            body: labels.day(_date),
            onRetry: () => ref.invalidate(provider),
          );
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 12.0;
              const pad = 12.0;
              final inner = constraints.maxWidth - pad * 2;
              final columns = (inner / 380).floor().clamp(1, 3);
              final width = (inner - gap * (columns - 1)) / columns;
              return ListView(
                padding: const EdgeInsets.all(pad),
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 4,
                      bottom: 8,
                    ),
                    child: Text(
                      '${labels.couriersCount(rows.length)} · '
                      '${labels.sortedByDelivered}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final row in rows)
                        SizedBox(
                          width: width,
                          child: CourierDayCard(
                            summary: row,
                            onTap: row.canReplay
                                ? () => openCourierDayReplay(
                                    context,
                                    partyType: row.partyType,
                                    party: row.party,
                                    date: _date,
                                    name: row.displayName,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _DateBar extends StatelessWidget {
  const _DateBar({
    required this.date,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  final DateTime date;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: labels.previousDay,
            onPressed: onPrevious,
            icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
          ),
          Flexible(
            child: TextButton.icon(
              onPressed: onPick,
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(
                labels.day(date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          IconButton(
            tooltip: labels.nextDay,
            onPressed: onNext,
            icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

/// One courier's day at a glance.
class CourierDayCard extends StatelessWidget {
  const CourierDayCard({super.key, required this.summary, this.onTap});

  final CourierDaySummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final name = summary.displayName.isEmpty
        ? l10n.commonNotSpecified
        : summary.displayName;
    final moving = Duration(seconds: summary.movingSeconds);
    final stopped = Duration(seconds: summary.stoppedSeconds);
    final alerts = summary.alertsByType.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: PosBrand.blush,
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style: const TextStyle(
                        color: PosBrand.berryDeep,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (summary.branch.isNotEmpty)
                          Text(
                            summary.branch,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (onTap != null)
                    Tooltip(
                      message: labels.replayDay,
                      child: const Icon(
                        Icons.replay_circle_filled_outlined,
                        color: PosBrand.plum,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _BigCount(
                    label: labels.deliveredLabel,
                    value: summary.delivered,
                    color: kTrackingGood,
                  ),
                  _BigCount(
                    label: labels.failedLabel,
                    value: summary.failed,
                    color: summary.failed > 0
                        ? kTrackingBad
                        : theme.colorScheme.outline,
                  ),
                  _BigCount(
                    label: labels.outLabel,
                    value: summary.out,
                    color: PosBrand.plum,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _IconText(
                    icon: Icons.route_outlined,
                    text: labels.km(summary.distanceMeters),
                  ),
                  _IconText(
                    icon: Icons.schedule,
                    text: labels.pingRange(summary.first, summary.last),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _MovingStoppedBar(moving: moving, stopped: stopped),
              const SizedBox(height: 4),
              Text(
                labels.movingVsStopped(moving, stopped),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 10),
              if (alerts.isEmpty && summary.alertTotal == 0)
                Text(
                  labels.noAlerts,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (alerts.isEmpty)
                      TrackingPill(
                        label: '${labels.alerts}: ${summary.alertTotal}',
                        color: kTrackingBad,
                        icon: Icons.warning_amber_rounded,
                      ),
                    for (final alert in alerts)
                      TrackingPill(
                        label:
                            '${courierAlertTypeLabel(l10n, alert.key)} · ${alert.value}',
                        color: kTrackingBad,
                        icon: Icons.warning_amber_rounded,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigCount extends StatelessWidget {
  const _BigCount({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }
}

class _IconText extends StatelessWidget {
  const _IconText({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: theme.colorScheme.outline),
        const SizedBox(width: 4),
        Text(text, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Green moving / amber stopped proportion bar.
class _MovingStoppedBar extends StatelessWidget {
  const _MovingStoppedBar({required this.moving, required this.stopped});

  final Duration moving;
  final Duration stopped;

  @override
  Widget build(BuildContext context) {
    final m = moving.inSeconds, s = stopped.inSeconds;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 8,
        child: m + s == 0
            ? Container(color: PosBrand.line)
            : Row(
                children: [
                  if (m > 0)
                    Expanded(flex: m, child: Container(color: kTrackingGood)),
                  if (s > 0)
                    Expanded(
                      flex: s,
                      child: Container(
                        color: kTrackingWarn.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
