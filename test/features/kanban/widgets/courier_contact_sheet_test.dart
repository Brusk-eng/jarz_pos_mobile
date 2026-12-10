// Courier visibility on the Kanban: the contact sheet, the chip on the card
// face, and the courier block in the expanded card.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/kanban/models/courier_run_progress.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';
import 'package:jarz_pos/src/features/kanban/widgets/courier_contact_sheet.dart';
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';

class _FakeKanbanNotifier extends StateNotifier<KanbanState>
    implements KanbanNotifier {
  _FakeKanbanNotifier(Map<String, List<InvoiceCard>> invoices)
      : super(KanbanState(invoices: invoices));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InvoiceCard _order({
  String id = 'ACC-SINV-0001',
  String status = 'Out for Delivery',
  String? courier = 'Ahmed Hassan Mahmoud Abdelrahman',
  String? courierParty = 'HR-EMP-0007',
  String? courierPartyType = 'Employee',
  String? courierPhone = '01012345678',
  bool isPickup = false,
  int? sequence,
}) {
  return InvoiceCard(
    id: id,
    invoiceIdShort: id,
    customerName: 'Sarah Johnson',
    customer: 'CUST-0042',
    territory: 'Maadi',
    status: status,
    postingDate: '2026-12-10',
    deliverySlotLabel: 'Dec 10 - 5:00 PM',
    grandTotal: 450,
    netTotal: 450,
    totalTaxesAndCharges: 0,
    fullAddress: '12 Nile St, Maadi, Cairo',
    items: const [],
    requiresAcceptanceFlag: false,
    outstandingAmount: 0,
    isPickup: isPickup,
    courier: courier,
    courierParty: courierParty,
    courierPartyType: courierPartyType,
    courierPhone: courierPhone,
    deliverySequence: sequence,
  );
}

Widget _app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

Future<List<Uri>> _pumpSheet(
  WidgetTester tester, {
  required InvoiceCard invoice,
  CourierRunProgress? progress,
  Locale locale = const Locale('en'),
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final launched = <Uri>[];
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: CourierContactSheet(
          invoice: invoice,
          runProgress: progress,
          launcher: (uri) async {
            launched.add(uri);
            return true;
          },
        ),
      ),
      locale: locale,
    ),
  );
  await tester.pump();
  return launched;
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required InvoiceCard subject,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        kanbanProvider.overrideWith(
          (ref) => _FakeKanbanNotifier({'board': [subject]}),
        ),
        isLineManagerProvider.overrideWithValue(false),
        canActAsLineManagerProvider.overrideWithValue(false),
        managerAccessProvider.overrideWith((ref) => false),
      ],
      child: _app(
        Scaffold(
          body: ListView(
            children: [
              // Same harness as the run-progress tests. The ListView stretches
              // the card to the view width; the chip's own narrow-width
              // behaviour is covered by the CourierChip test below.
              SizedBox(width: 380, child: InvoiceCardWidget(invoice: subject)),
            ],
          ),
        ),
        locale: locale,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('CourierContactSheet', () {
    testWidgets('with a phone: shows the number and Call / WhatsApp / Copy',
        (tester) async {
      final launched = await _pumpSheet(tester, invoice: _order());

      expect(find.text('Ahmed Hassan Mahmoud Abdelrahman'), findsOneWidget);
      expect(find.text('Rider'), findsOneWidget);
      expect(find.text('01012345678'), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_sheet_call')), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_sheet_whatsapp')), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_sheet_copy')), findsOneWidget);
      expect(find.text('Copy number'), findsOneWidget);
      expect(find.textContaining('No phone number'), findsNothing);
      expect(find.textContaining('Sarah Johnson'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('courier_sheet_call')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('courier_sheet_whatsapp')));
      await tester.pump();
      expect(launched, [
        Uri(scheme: 'tel', path: '01012345678'),
        Uri.parse('https://wa.me/201012345678'),
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a phone: the no-phone line and no dead buttons',
        (tester) async {
      await _pumpSheet(tester, invoice: _order(courierPhone: null));

      expect(
        find.text('No phone number on file for this courier'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('courier_sheet_call')), findsNothing);
      expect(find.byKey(const ValueKey('courier_sheet_whatsapp')), findsNothing);
      expect(find.byKey(const ValueKey('courier_sheet_copy')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('labels a Supplier courier as a delivery company',
        (tester) async {
      await _pumpSheet(
        tester,
        invoice: _order(courier: 'Bosta', courierPartyType: 'Supplier'),
      );
      expect(find.text('Delivery company'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows this stop\'s run progress when given', (tester) async {
      await _pumpSheet(
        tester,
        invoice: _order(sequence: 3),
        progress: const CourierRunProgress(
          courierKey: 'HR-EMP-0007',
          courierLabel: 'Ahmed',
          total: 5,
          delivered: 2,
          failed: 0,
        ),
      );
      expect(find.text('Stop 3 · 2/5 delivered'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Arabic, RTL, on a 320 px phone without overflow',
        (tester) async {
      await _pumpSheet(
        tester,
        invoice: _order(),
        locale: const Locale('ar'),
        width: 320,
      );
      expect(find.text('مندوب التوصيل'), findsOneWidget);
      expect(find.text('اتصال'), findsOneWidget);
      expect(find.text('واتساب'), findsOneWidget);
      expect(find.text('نسخ الرقم'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Arabic no-phone line', (tester) async {
      await _pumpSheet(
        tester,
        invoice: _order(courierPhone: null, courierPartyType: 'Supplier'),
        locale: const Locale('ar'),
      );
      expect(find.text('لا يوجد رقم هاتف مسجل لهذا المندوب'), findsOneWidget);
      expect(find.text('شركة توصيل'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('courier chip on the card face', () {
    testWidgets('appears when a courier is assigned, with a call button',
        (tester) async {
      await _pumpCard(tester, subject: _order());

      expect(find.byKey(const ValueKey('courier_chip')), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_chip_call')), findsOneWidget);
      expect(find.text('Ahmed Hassan Mahmoud Abdelrahman'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('has no call button when no phone is on file', (tester) async {
      await _pumpCard(tester, subject: _order(courierPhone: null));

      expect(find.byKey(const ValueKey('courier_chip')), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_chip_call')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is absent when no courier is assigned', (tester) async {
      await _pumpCard(
        tester,
        subject: _order(
          status: 'Ready',
          courier: null,
          courierParty: null,
          courierPartyType: null,
          courierPhone: null,
        ),
      );
      expect(find.byKey(const ValueKey('courier_chip')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is absent on a pickup', (tester) async {
      await _pumpCard(tester, subject: _order(isPickup: true));
      expect(find.byKey(const ValueKey('courier_chip')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping it opens the contact sheet', (tester) async {
      await _pumpCard(tester, subject: _order());

      await tester.tap(find.byKey(const ValueKey('courier_chip')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('courier_contact_sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('courier_sheet_call')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders on an RTL card without overflow', (tester) async {
      await _pumpCard(
        tester,
        subject: _order(sequence: 2),
        locale: const Locale('ar'),
      );
      expect(find.byKey(const ValueKey('courier_chip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ellipsizes a long name in a narrow RTL slot', (tester) async {
      // The card caps the chip at half the row when the run badge shares it;
      // on a 320 px phone that is roughly 120 px.
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: CourierChip(invoice: _order(), onTap: () {}),
              ),
            ),
          ),
          locale: const Locale('ar'),
        ),
      );
      expect(find.byKey(const ValueKey('courier_chip_call')), findsOneWidget);
      expect(tester.getSize(find.byType(CourierChip)).width, lessThanOrEqualTo(120));
      expect(tester.takeException(), isNull);
    });
  });

  group('courier section in the expanded card', () {
    testWidgets('CourierContactSection shows name, number and actions',
        (tester) async {
      final launched = <Uri>[];
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: CourierContactSection(
              invoice: _order(),
              launcher: (uri) async {
                launched.add(uri);
                return true;
              },
            ),
          ),
        ),
      );
      expect(find.text('Courier'), findsOneWidget);
      expect(find.text('01012345678'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('courier_section_call')));
      await tester.pump();
      expect(launched.single, Uri(scheme: 'tel', path: '01012345678'));
      expect(
        find.byKey(const ValueKey('courier_section_whatsapp')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a phone shows the no-phone line only',
        (tester) async {
      await tester.pumpWidget(
        _app(Scaffold(body: CourierContactSection(invoice: _order(courierPhone: null)))),
      );
      expect(
        find.text('No phone number on file for this courier'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('courier_section_call')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
