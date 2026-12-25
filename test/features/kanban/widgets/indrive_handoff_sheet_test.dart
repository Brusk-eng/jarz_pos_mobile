// "Send with inDrive": which orders offer it, what it copies, and where it goes.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';
import 'package:jarz_pos/src/features/kanban/widgets/indrive_handoff_sheet.dart';
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';
import 'package:jarz_pos/src/features/pos/state/pos_notifier.dart';

class _FakeKanbanNotifier extends StateNotifier<KanbanState>
    implements KanbanNotifier {
  _FakeKanbanNotifier(Map<String, List<InvoiceCard>> invoices)
      : super(KanbanState(invoices: invoices));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePosNotifier extends StateNotifier<PosState> implements PosNotifier {
  _FakePosNotifier()
      : super(PosState(profiles: const [
          {'name': 'Dokki', 'latitude': 30.0465478, 'longitude': 31.2149796},
        ]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InvoiceCard _order({
  String status = 'Ready',
  bool isPickup = false,
  bool isReturn = false,
  double? lat = 30.0444196,
  double? lng = 31.2357116,
  String address = '12 Nile St, Maadi, Cairo',
  String? phone = '010 1234-5678',
}) {
  return InvoiceCard(
    id: 'ACC-SINV-0001',
    invoiceIdShort: 'ACC-SINV-0001',
    customerName: 'Test Customer',
    customer: 'CUST-0042',
    territory: 'Maadi',
    status: status,
    postingDate: '2026-12-25',
    deliverySlotLabel: 'Dec 25 - 5:00 PM',
    grandTotal: 450,
    netTotal: 450,
    totalTaxesAndCharges: 0,
    fullAddress: address,
    items: const [],
    requiresAcceptanceFlag: false,
    outstandingAmount: 0,
    isPickup: isPickup,
    posProfile: 'Dokki',
    isReturn: isReturn,
    addressLatitude: lat,
    addressLongitude: lng,
    customerPhone: phone,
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
        posNotifierProvider.overrideWith((ref) => _FakePosNotifier()),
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

/// Records everything written to the clipboard, oldest first.
List<String> _recordClipboard() {
  final copied = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

Future<List<Uri>> _pumpSheet(
  WidgetTester tester, {
  required InvoiceCard invoice,
  InDrivePlace? pickup,
  bool Function(Uri uri)? opens,
  bool isWeb = false,
  Locale locale = const Locale('en'),
  double width = 360,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final launched = <Uri>[];
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: InDriveHandoffSheet(
          invoice: invoice,
          pickup: pickup,
          isWeb: isWeb,
          launcher: (uri) async {
            launched.add(uri);
            return opens?.call(uri) ?? true;
          },
        ),
      ),
      locale: locale,
    ),
  );
  await tester.pump();
  return launched;
}

Future<void> _tapOpen(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('indrive_open')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test('offered on live deliveries only', () {
    expect(canSendWithInDrive(_order()), isTrue);
    expect(canSendWithInDrive(_order(status: 'Out for Delivery')), isTrue);
    expect(canSendWithInDrive(_order(isPickup: true)), isFalse);
    expect(canSendWithInDrive(_order(isReturn: true)), isFalse);
    for (final done in ['Delivered', 'Cancelled', 'Returned']) {
      expect(canSendWithInDrive(_order(status: done)), isFalse, reason: done);
    }
  });

  test('pin and phone text', () {
    expect(inDrivePinText(_order()), '30.044420,31.235712');
    expect(inDrivePinText(_order(lat: null)), isNull);
    expect(inDrivePinText(_order(lat: 0, lng: 0)), isNull);
    expect(inDrivePhoneText('+20 101-234 5678'), '+201012345678');
    expect(inDrivePhoneText(' - '), isNull);
    expect(inDrivePhoneText(null), isNull);
  });

  testWidgets('copies every detail, location last, then opens courier mode',
      (tester) async {
    final copied = _recordClipboard();
    final launched = await _pumpSheet(tester, invoice: _order());
    await _tapOpen(tester);

    expect(copied, [
      '01012345678',
      '12 Nile St, Maadi, Cairo',
      '30.044420,31.235712',
    ]);
    expect(
      launched.map((u) => u.toString()),
      [
        'indriver://open/client/city?action=courier'
            '&end_latitude=30.044420&end_longitude=31.235712'
            '&end_name=12%20Nile%20St%2C%20Maadi%2C%20Cairo'
            '&source=super_app',
      ],
    );
    expect(find.byKey(const ValueKey('indrive_failed')), findsNothing);
  });

  test('the ride link matches the one another site opens inDrive with', () {
    expect(
      inDriveUri(
        courier: false,
        destination: (latitude: 30.059257, longitude: 31.053505, name: 'ش ٢'),
      ).toString(),
      'indrive://open/client/city?end_latitude=30.059257'
      '&end_longitude=31.053505&end_name=%D8%B4%20%D9%A2&source=super_app',
    );
  });

  test('branch pickup comes from the branch list', () {
    final profiles = [
      {'name': 'Dokki', 'latitude': 30.0465478, 'longitude': 31.2149796},
      {'name': 'Factory Desk', 'latitude': null, 'longitude': null},
      {'name': 'Old server'},
    ];
    expect(inDriveBranchPlace(profiles, 'Dokki'), (
      latitude: 30.0465478,
      longitude: 31.2149796,
      name: 'Jarz Dokki',
    ));
    for (final name in ['Factory Desk', 'Old server', 'Nowhere', '', null]) {
      expect(inDriveBranchPlace(profiles, name), isNull, reason: '$name');
    }
  });

  testWidgets('sends the branch as pickup, in both ways of opening',
      (tester) async {
    _recordClipboard();
    final launched = await _pumpSheet(
      tester,
      invoice: _order(),
      pickup: (latitude: 30.0465478, longitude: 31.2149796, name: 'Jarz Dokki'),
    );
    await _tapOpen(tester);
    await tester.tap(find.byKey(const ValueKey('indrive_open_ride')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(launched.map((u) => u.scheme), ['indriver', 'indrive']);
    expect(
      launched.map((u) => u.queryParameters['action']),
      ['courier', null],
    );
    for (final uri in launched) {
      expect(uri.queryParameters['start_latitude'], '30.046548');
      expect(uri.queryParameters['start_longitude'], '31.214980');
      expect(uri.queryParameters['start_name'], 'Jarz Dokki');
      expect(uri.queryParameters['end_latitude'], '30.044420');
    }
  });

  testWidgets('falls back to the web link when the app does not open',
      (tester) async {
    _recordClipboard();
    final launched = await _pumpSheet(
      tester,
      invoice: _order(),
      opens: (uri) => uri.scheme == 'https',
    );
    await _tapOpen(tester);
    expect(launched, hasLength(2));
    expect(launched.last, inDriveCourierWebUri);
    expect(find.byKey(const ValueKey('indrive_failed')), findsNothing);
  });

  testWidgets('says so when nothing opens, and can be tried again',
      (tester) async {
    _recordClipboard();
    final launched =
        await _pumpSheet(tester, invoice: _order(), opens: (_) => false);
    await _tapOpen(tester);
    expect(find.byKey(const ValueKey('indrive_failed')), findsOneWidget);
    await _tapOpen(tester);
    expect(launched, hasLength(4));
  });

  testWidgets('a browser only gets the web link', (tester) async {
    _recordClipboard();
    final launched = await _pumpSheet(tester, invoice: _order(), isWeb: true);
    await _tapOpen(tester);
    expect(launched, [inDriveCourierWebUri]);
  });

  testWidgets('one row can be copied alone', (tester) async {
    final copied = _recordClipboard();
    await _pumpSheet(tester, invoice: _order());
    await tester.tap(find.byKey(const ValueKey('indrive_copy_phone')));
    await tester.pump();
    expect(copied, ['01012345678']);
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('no pin: says so and still opens', (tester) async {
    final copied = _recordClipboard();
    final launched = await _pumpSheet(
      tester,
      invoice: _order(lat: null, lng: null, phone: null),
    );
    expect(find.byKey(const ValueKey('indrive_no_pin')), findsOneWidget);
    expect(find.byKey(const ValueKey('indrive_copy_phone')), findsNothing);
    await _tapOpen(tester);
    expect(copied, ['12 Nile St, Maadi, Cairo']);
    expect(launched.single.queryParameters, isNot(contains('end_latitude')));
    expect(find.byKey(const ValueKey('indrive_open_ride')), findsNothing);
    expect(launched, hasLength(1));
  });

  testWidgets('Arabic, narrow phone, long address: no overflow',
      (tester) async {
    await _pumpSheet(
      tester,
      invoice: _order(address: 'شارع النيل، المعادي، عمارة ١٢، الدور الثالث ' * 5),
      locale: const Locale('ar'),
      width: 320,
    );
    expect(find.text('فتح إن درايف'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card menu opens the sheet for a delivery', (tester) async {
    await _pumpCard(tester, subject: _order());
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send with inDrive'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('indrive_sheet')), findsOneWidget);
    // The card hands over its own branch as the pickup point.
    final sheet = tester
        .widget<InDriveHandoffSheet>(find.byType(InDriveHandoffSheet));
    expect(sheet.pickup?.name, 'Jarz Dokki');
  });

  testWidgets('card menu hides it on a pickup', (tester) async {
    await _pumpCard(tester, subject: _order(isPickup: true));
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.text('Send with inDrive'), findsNothing);
  });
}
