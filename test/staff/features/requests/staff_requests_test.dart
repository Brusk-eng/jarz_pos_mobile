import 'package:flutter/widgets.dart' show Key;
import 'package:flutter/material.dart' show Icons, Scaffold;
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/staff/features/requests/staff_requests_screen.dart';

import '../tasks/fake_staff_api.dart';

void main() {
  testWidgets('lists requests with status chips and cancels a pending one',
      (tester) async {
    final api = FakeStaffApi((m, a) {
      if (m.endsWith('get_my_requests')) {
        return {
          'ok': true,
          'requests': [
            {'doctype': 'Employee Advance', 'name': 'ADV-1', 'amount': 500,
             'status': 'Pending', 'reason': 'rent', 'salary_month': '2026-12'},
            {'doctype': 'Jarz Day Off Request', 'name': 'DO-1',
             'from_date': '2026-12-10', 'to_date': '2026-12-11',
             'kind': 'Sick', 'day_off_kind': 'Sick', 'status': 'Approved'},
          ],
        };
      }
      return {'ok': true};
    });
    await tester.pumpWidget(staffTestApp(api, const StaffRequestsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Advance · 500'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Cancel request'), findsOneWidget); // only the pending one

    await tester.tap(find.text('Cancel request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, cancel'));
    await tester.pumpAndSettle();
    expect(api.callsTo('cancel_my_advance_request').single.args,
        {'name': 'ADV-1'});
  });

  testWidgets('new advance request validates then posts', (tester) async {
    final api = FakeStaffApi((m, a) =>
        m.endsWith('get_my_requests') ? {'ok': true, 'requests': []} : {'ok': true});
    await tester.pumpWidget(staffTestApp(api, const StaffRequestsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('submit_request')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid amount.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('advance_amount')), '300');
    await tester.enterText(find.byKey(const Key('request_reason')), 'rent');
    await tester.tap(find.byKey(const Key('submit_request')));
    await tester.pumpAndSettle();
    final c = api.callsTo('request_advance').single.args!;
    expect(c['amount'], 300);
    expect(c['reason'], 'rent');
  });

  testWidgets('backend refusal code is shown in friendly text', (tester) async {
    final api = FakeStaffApi((m, a) =>
        {'ok': false, 'code': 'OVERLAP', 'message': 'overlap'});
    await tester.pumpWidget(
        staffTestApp(api, const Scaffold(body: StaffNewRequestSheet())));
    await tester.enterText(find.byKey(const Key('advance_amount')), '100');
    await tester.enterText(find.byKey(const Key('request_reason')), 'x');
    await tester.tap(find.byKey(const Key('submit_request')));
    await tester.pumpAndSettle();
    expect(find.text('You already have a request that overlaps these dates.'),
        findsOneWidget);
  });
}
