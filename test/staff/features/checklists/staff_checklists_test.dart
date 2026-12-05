import 'package:flutter/material.dart' show Icons, EditableText;
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/staff/features/checklists/staff_checklists_screen.dart';

import '../tasks/fake_staff_api.dart';

Map<String, dynamic> _item(String name, String status, {Map<String, dynamic>? extra}) => {
      'name': name,
      'title': 'Item $name',
      'status': status,
      'response_type': 'Check',
      'can_complete': status == 'Pending',
      'can_undo': status == 'Done',
      ...?extra,
    };

void main() {
  testWidgets('lists items, completes a reading with photo, undoes another',
      (tester) async {
    final api = FakeStaffApi((m, a) {
      if (m.endsWith('get_my_checklist')) {
        return {
          'location': 'L1',
          'locations': [],
          'items': [
            _item('A', 'Pending', extra: {
              'response_type': 'Reading',
              'reading_unit': 'C',
              'photo_required': true,
            }),
            _item('B', 'Done'),
          ],
          'person_items': [],
          'counts': {'total': 2, 'done': 1, 'pending': 1, 'overdue': 0},
        };
      }
      return {'name': 'A'};
    });
    await tester.pumpWidget(staffTestApp(api, const StaffChecklistsScreen(),
        overrides: [
          staffPhotoPickerProvider.overrideWithValue(
              (source) async => (data: 'QUJD', filename: 'p.jpg')),
        ]));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 done'), findsOneWidget);

    await tester.tap(find.text('Done').first); // the Pending item's button
    await tester.pumpAndSettle();
    // photo required but missing
    await tester.enterText(find.byType(EditableText).first, '4.5');
    await tester.tap(find.text('Mark done'));
    await tester.pumpAndSettle();
    expect(find.text('A photo is required.'), findsOneWidget);
    expect(api.callsTo('complete_item'), isEmpty);

    await tester.tap(find.byIcon(Icons.photo_camera));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark done'));
    await tester.pumpAndSettle();
    final c = api.callsTo('complete_item').single.args!;
    expect(c['name'], 'A');
    expect(c['value'], 4.5);
    expect(c['photo_data'], 'QUJD');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(api.callsTo('undo_item').single.args, {'name': 'B'});
  });
}
