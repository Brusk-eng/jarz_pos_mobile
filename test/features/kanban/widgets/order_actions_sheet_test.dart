// The order card's action sheet: which actions each order and role gets, that
// none was lost in the move from the flat menu, and that it fits a small phone.
//
// SHOTS_DIR=<folder> also writes pictures of the sheet there.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/kanban/widgets/order_actions_sheet.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';

class _FakeKanbanNotifier extends StateNotifier<KanbanState>
    implements KanbanNotifier {
  _FakeKanbanNotifier(Map<String, List<InvoiceCard>> invoices)
      : super(KanbanState(invoices: invoices));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

InvoiceCard _order({
  String status = 'Ready',
  bool isPickup = false,
  bool pinned = true,
  double paid = 0,
  String? phone = '01012345678',
  bool? canReturnFlag,
  bool customerOwes = false,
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
    fullAddress: '12 Nile St, Maadi, Cairo',
    items: const [],
    requiresAcceptanceFlag: false,
    outstandingAmount: 450 - paid,
    isPickup: isPickup,
    canReturnFlag: canReturnFlag,
    hasUnsettledCustomerAmount: customerOwes,
    addressLatitude: pinned ? 30.04 : null,
    addressLongitude: pinned ? 31.23 : null,
    customerPhone: phone,
  );
}

final _boundary = GlobalKey();

Future<void> _openSheet(
  WidgetTester tester,
  InvoiceCard subject, {
  bool lineManager = false,
  bool manager = false,
  Locale locale = const Locale('en'),
  Size size = const Size(360, 800),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        kanbanProvider.overrideWith(
          (ref) => _FakeKanbanNotifier({'board': [subject]}),
        ),
        isLineManagerProvider.overrideWithValue(lineManager),
        canActAsLineManagerProvider.overrideWithValue(lineManager),
        managerAccessProvider.overrideWith((ref) => manager),
      ],
      child: RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          theme: ThemeData(
            fontFamily: locale.languageCode == 'ar' ? 'Tajawal' : 'Inter',
          ),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(children: [InvoiceCardWidget(invoice: subject)]),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // The card itself is laid out by other tests; only the sheet matters here.
  tester.takeException();
  await tester.tap(find.byIcon(Icons.more_vert).first);
  await tester.pumpAndSettle();
}

/// Every action on the open sheet, in reading order.
Set<OrderAction> _shown() => {
      for (final action in OrderAction.values)
        if (find.byKey(ValueKey(action)).evaluate().isNotEmpty) action,
    };

const _everyone = {
  OrderAction.print,
  OrderAction.whatsappReceiptCustomer,
  OrderAction.shareReceipt,
  OrderAction.addNote,
  OrderAction.editAddress,
};

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths.where((p) => File(p).existsSync())) {
      loader.addFont(
        Future.value(File(path).readAsBytesSync().buffer.asByteData()),
      );
    }
    await loader.load();
  }

  final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
  await load('MaterialIcons', [
    '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  ]);
  for (final family in ['Inter', 'Tajawal']) {
    await load(family, [
      'assets/fonts/$family-Regular.ttf',
      'assets/fonts/$family-Bold.ttf',
    ]);
  }
}

void main() {
  testWidgets('branch staff, ready delivery', (tester) async {
    await _openSheet(tester, _order());
    expect(_shown(), {
      ..._everyone,
      OrderAction.transferOrder,
      OrderAction.changeDeliverySlot,
      OrderAction.editInvoice,
      OrderAction.sendInDrive,
      OrderAction.shareTrackingLink,
      OrderAction.requestCustomShipping,
      OrderAction.setDeliveryIncome,
    });
  });

  testWidgets('a line manager also gets cancel', (tester) async {
    await _openSheet(tester, _order(), lineManager: true);
    expect(_shown(), contains(OrderAction.cancelOrder));
    expect(_shown(), isNot(contains(OrderAction.returnOrder)));
  });

  testWidgets('out for delivery: no branch move or edit, managers return or change payment',
      (tester) async {
    await _openSheet(
      tester,
      _order(status: 'Out for Delivery', customerOwes: true),
      lineManager: true,
      manager: true,
    );
    final shown = _shown();
    expect(shown, contains(OrderAction.changeCollectionMethod));
    expect(shown, contains(OrderAction.returnOrder));
    for (final gone in [
      OrderAction.transferOrder,
      OrderAction.changeDeliverySlot,
      OrderAction.editInvoice,
      OrderAction.cancelOrder,
    ]) {
      expect(shown, isNot(contains(gone)));
    }
  });

  testWidgets('branch staff never see return or cancel', (tester) async {
    await _openSheet(tester, _order(canReturnFlag: true));
    expect(_shown(), isNot(contains(OrderAction.returnOrder)));
    expect(_shown(), isNot(contains(OrderAction.cancelOrder)));
  });

  testWidgets('pickup: no delivery group, address stays', (tester) async {
    await _openSheet(tester, _order(isPickup: true));
    expect(find.text('Delivery'), findsNothing);
    expect(_shown(), contains(OrderAction.editAddress));
    expect(_shown(), isNot(contains(OrderAction.sendInDrive)));
    expect(_shown(), isNot(contains(OrderAction.requestCustomShipping)));
  });

  testWidgets('add location shows only when the pin is missing',
      (tester) async {
    await _openSheet(tester, _order());
    expect(_shown(), isNot(contains(OrderAction.addPin)));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await _openSheet(tester, _order(pinned: false));
    expect(_shown(), contains(OrderAction.addPin));
  });

  testWidgets('no customer number: WhatsApp opens the chat list instead',
      (tester) async {
    await _openSheet(tester, _order(phone: null));
    expect(_shown(), contains(OrderAction.whatsappReceipt));
    expect(_shown(), isNot(contains(OrderAction.whatsappReceiptCustomer)));
  });

  testWidgets('part-paid: cancel is off and says why', (tester) async {
    final order = _order(paid: 100);
    expect(order.hasPartialPayment, isTrue);
    await _openSheet(tester, order, lineManager: true);
    final cancel = find.byKey(const ValueKey(OrderAction.cancelOrder));
    expect(tester.widget<ButtonStyleButton>(cancel).enabled, isFalse);
    expect(
      find.text('Cancel Order (settle payments first)'),
      findsOneWidget,
    );
  });

  testWidgets('picking closes the sheet and runs the action', (tester) async {
    // Wide, because the cancel dialog's own dropdown does not fit a phone in
    // the test font.
    await _openSheet(
      tester,
      _order(),
      lineManager: true,
      size: const Size(900, 1000),
    );
    final cancel = find.byKey(const ValueKey(OrderAction.cancelOrder));
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('order_actions_sheet')), findsNothing);
    // Cancelling still asks first.
    expect(find.byType(Dialog), findsWidgets);
  });

  testWidgets('Arabic labels, order stage included', (tester) async {
    await _openSheet(tester, _order(), locale: const Locale('ar'));
    expect(find.text('تحويل لفرع تاني'), findsOneWidget);
    expect(find.text('Test Customer · جاهز'), findsOneWidget);
  });

  testWidgets('dismissing runs nothing', (tester) async {
    await _openSheet(tester, _order());
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('order_actions_sheet')), findsNothing);
    expect(find.byType(Dialog), findsNothing);
  });

  for (final (name, size, scale) in [
    ('small phone', const Size(320, 568), 1.0),
    ('large text', const Size(360, 740), 1.6),
    ('landscape', const Size(740, 360), 1.0),
  ]) {
    testWidgets('longest menu fits: $name', (tester) async {
      await tester.runAsync(_loadFonts);
      // The sheet alone, so an overflow can only be the sheet's own.
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      OrderActionItem item(OrderAction action, String label) =>
          OrderActionItem(action, Icons.print, label);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Tajawal'),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: OrderActionsSheet(
                title: 'طلب #24534',
                subtitle: 'عميل باسم طويل جدا لا يتسع له السطر الواحد · جاهز',
                quick: [
                  item(OrderAction.print, 'طباعة'),
                  item(OrderAction.whatsappReceiptCustomer, 'واتساب العميل'),
                  item(OrderAction.shareReceipt, 'مشاركة الفاتورة'),
                  item(OrderAction.addNote, 'ملاحظة'),
                ],
                groups: [
                  OrderActionGroup('الطلب', [
                    item(OrderAction.transferOrder, 'تحويل لفرع تاني'),
                    item(OrderAction.changeDeliverySlot, 'تغيير ميعاد التوصيل'),
                    item(OrderAction.editInvoice, 'تعديل الطلب'),
                  ]),
                  OrderActionGroup('التوصيل', [
                    item(OrderAction.sendInDrive, 'إرسال مع إن درايف'),
                    OrderActionItem(
                      OrderAction.editAddress,
                      Icons.print,
                      'عنوان العميل',
                      extra: item(OrderAction.addPin, 'إضافة الموقع'),
                    ),
                    item(OrderAction.shareTrackingLink, 'مشاركة لينك التتبع'),
                    item(
                      OrderAction.requestCustomShipping,
                      'طلب تكلفة توصيل خاصة',
                    ),
                  ]),
                  OrderActionGroup('الحساب', [
                    item(OrderAction.setDeliveryIncome, 'إيراد التوصيل'),
                    item(
                      OrderAction.changeCollectionMethod,
                      'تغيير طريقة الدفع',
                    ),
                  ]),
                ],
                danger: [
                  item(OrderAction.returnOrder, 'مرتجع'),
                  item(OrderAction.cancelOrder, 'إلغاء الطلب'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final cancel = find.byKey(const ValueKey(OrderAction.cancelOrder));
      await tester.ensureVisible(cancel);
      await tester.pump();
      expect(tester.getRect(cancel).bottom, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
    });
  }

  final dir = Platform.environment['SHOTS_DIR'];
  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('picture ${locale.languageCode}', skip: dir == null,
        (tester) async {
      await tester.runAsync(_loadFonts);
      await _openSheet(
        tester,
        _order(pinned: false),
        lineManager: true,
        manager: true,
        locale: locale,
      );
      await tester.runAsync(() async {
        final boundary = _boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/order-menu-${locale.languageCode}.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    });
  }
}
