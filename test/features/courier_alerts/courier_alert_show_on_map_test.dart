import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/courier_alerts/data/courier_alert_models.dart';
import 'package:jarz_pos/src/features/courier_alerts/presentation/courier_alert_sheet.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';

final _labels = CourierTrackingLabels.forLanguage('en');

Future<void> _pump(WidgetTester tester, CourierAlert alert) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCourierAlertSheet(context, alert),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/fleet/day',
        builder: (_, state) => Scaffold(body: Text('replay ${state.uri.query}')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an alert with a courier and a time opens the day replay there', (
    tester,
  ) async {
    await _pump(
      tester,
      CourierAlert(
        name: 'CA-1',
        anomalyType: 'Speeding',
        severity: CourierAlertSeverity.high,
        status: CourierAlertStatus.reviewed,
        detectedOn: DateTime(2026, 12, 3, 14, 5, 9),
        partyType: 'Employee',
        party: 'HR-EMP-5',
        partyName: 'Ahmed',
      ),
    );

    await tester.tap(find.text(_labels.showOnMap));
    await tester.pumpAndSettle();

    final text = tester.widget<Text>(find.textContaining('replay ')).data!;
    final query = Uri.splitQueryString(text.substring('replay '.length));
    expect(query['party_type'], 'Employee');
    expect(query['party'], 'HR-EMP-5');
    expect(query['date'], '2026-12-03');
    expect(query['at'], '2026-12-03 14:05:09');
    expect(query['name'], 'Ahmed');
  });

  testWidgets('an alert without a courier offers no map', (tester) async {
    await _pump(
      tester,
      const CourierAlert(
        name: 'CA-2',
        anomalyType: 'Ping Gap',
        severity: CourierAlertSeverity.low,
        status: CourierAlertStatus.reviewed,
      ),
    );
    expect(find.text(_labels.showOnMap), findsNothing);
  });
}
