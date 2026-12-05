import 'package:flutter/widgets.dart' show Key;
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/staff/features/approvals/staff_approvals_screen.dart';

import '../tasks/fake_staff_api.dart';

void main() {
  FakeStaffApi make({String? decideCode}) => FakeStaffApi((m, a) {
        if (m.endsWith('get_pending_requests')) {
          return {
            'ok': true,
            'requests': [
              {'doctype': 'Employee Advance', 'name': 'ADV-9',
               'employee_name': 'Mona', 'amount': 800, 'reason': 'urgent'},
              {'doctype': 'Jarz Day Off Request', 'name': 'DO-4',
               'employee_name': 'Omar', 'from_date': '2026-12-12',
               'to_date': '2026-12-12'},
            ],
          };
        }
        if (m.endsWith('get_paying_accounts')) {
          return {'ok': true, 'accounts': [
            {'name': 'Cash - J', 'label': 'Cash Main'},
          ]};
        }
        if (decideCode != null) {
          return {'ok': false, 'code': decideCode, 'message': 'x'};
        }
        return {'ok': true};
      });

  testWidgets('advance approval needs an account, then posts it',
      (tester) async {
    final api = make();
    await tester.pumpWidget(staffTestApp(api, const StaffApprovalsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Mona · Advance 800'), findsOneWidget);
    await tester.tap(find.text('Mona · Advance 800'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('approve_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Pick the account the money is paid from.'),
        findsOneWidget);
    expect(api.callsTo('decide_request'), isEmpty);

    await tester.tap(find.byKey(const Key('paying_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash Main').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('approve_btn')));
    await tester.pumpAndSettle();
    final c = api.callsTo('decide_request').single.args!;
    expect(c['doctype'], 'Employee Advance');
    expect(c['approve'], true);
    expect(c['paying_account'], 'Cash - J');
  });

  testWidgets('day-off ROSTER_REFUSED is explained; reject needs a note',
      (tester) async {
    final api = make(decideCode: 'ROSTER_REFUSED');
    await tester.pumpWidget(staffTestApp(api, const StaffApprovalsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Omar'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('reject_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Write the reason for rejecting.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('approve_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('roster does not allow'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsNothing);
  });
}
