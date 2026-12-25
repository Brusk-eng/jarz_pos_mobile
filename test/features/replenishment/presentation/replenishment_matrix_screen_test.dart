import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/core/constants/business_constants.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/replenishment_matrix_screen.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/widgets/packing_guide_sheet.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/possible_duplicate_dialog.dart';

import '../../../helpers/mock_services.dart';

Map<String, dynamic> _item(String code, String name, num onHand, num send) => {
  'item_code': code,
  'item_name': name,
  'stock_uom': 'Nos',
  'jar_size': 'medium',
  'on_hand': onHand,
  'stock_is_negative': false,
  'sells_per_day': 3.0,
  'days_of_cover': 2.0,
  'target_days': 14,
  'suggested_qty': send,
  'available_at_source': 30,
  'send_now': send,
  'short_by': 0,
};

Map<String, dynamic> _branch(String wh, String name, List items) => {
  'warehouse': wh,
  'branch': name,
  'items': items,
  'summary': {'items_below_cover': 1, 'total_send_now': 0, 'negative_bins': 0},
};

// Factory holds 30 Lotus and 10 Mango; Dokki 12 + Nasr 18 Lotus = pool fully
// assigned, Mango 4 + 2 leaves 4 free.
Map<String, dynamic> _plan() => {
  'generated_on': '2026-09-11 08:00:00',
  'company': 'Jarz',
  'cover_days': 14,
  'sales_days': 30,
  'source': {
    'warehouse': 'Finished Goods - J',
    'available': {'JAR-LOTUS': 30, 'JAR-MANGO': 10},
  },
  'branches': [
    _branch('Dokki - J', 'Dokki', [
      _item('JAR-LOTUS', 'Lotus Jar', 5, 12),
      _item('JAR-MANGO', 'Mango Jar', 5, 4),
    ]),
    _branch('Nasr - J', 'Nasr City', [
      _item('JAR-LOTUS', 'Lotus Jar', 5, 18),
      _item('JAR-MANGO', 'Mango Jar', 5, 2),
    ]),
  ],
  'summary': {'branches': 2},
};

const _roles = UserRoles(user: 'm@jarz', roles: [RoleNames.jarzManager]);

/// Answers a submit_transfer that carries check_duplicates with
/// needs_confirmation, and one without it with a posted entry.
class _DupDio extends MockDio {
  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    if (path == ApiEndpoints.submitTransfer) {
      final asked = data is Map && data['check_duplicates'] == 1;
      setResponse(
        path,
        createSuccessResponse(
          data: asked
              ? {
                  'ok': false,
                  'needs_confirmation': true,
                  'possible_duplicates': [
                    {
                      'reference': 'HND-0001',
                      'state': 'pending',
                      'by_name': 'Ahmed',
                      'items': [
                        {'item_code': 'JAR-LOTUS', 'item_name': 'Lotus Jar', 'qty': 18},
                      ],
                    },
                  ],
                }
              : {'stock_entry': 'MAT-STE-1'},
        ),
      );
    }
    return super.post<T>(path, data: data, queryParameters: queryParameters);
  }
}

Future<MockDio> _pump(
  WidgetTester tester, {
  Size size = const Size(420, 900),
  MockDio? mock,
}) async {
  final dio = mock ?? MockDio();
  dio.setResponse(
    ApiEndpoints.getBranchReplenishment,
    createSuccessResponse(data: _plan()),
  );
  dio.setResponse(
    ApiEndpoints.submitTransfer,
    createSuccessResponse(data: {'stock_entry': 'MAT-STE-1'}),
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        userRolesFutureProvider.overrideWith((ref) async => _roles),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ReplenishmentMatrixScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return dio;
}

void main() {
  testWidgets('shows every branch and item with factory left', (tester) async {
    await _pump(tester);
    expect(find.text('Dokki'), findsOneWidget);
    expect(find.text('Nasr City'), findsOneWidget);
    expect(find.text('Lotus Jar'), findsOneWidget);
    expect(find.text('Mango Jar'), findsOneWidget);
    expect(find.text('Factory left'), findsOneWidget);
  });

  testWidgets('plus on a full pool takes the jar from the other branch', (
    tester,
  ) async {
    await _pump(tester);
    // Row 0 is Lotus; first add button belongs to Dokki.
    await tester.tap(find.byTooltip('One more').first);
    await tester.pumpAndSettle();
    expect(find.text('13'), findsOneWidget); // Dokki 12 -> 13
    expect(find.text('17'), findsOneWidget); // Nasr 18 -> 17
  });

  testWidgets('sends only to the ticked branch', (tester) async {
    final dio = await _pump(tester);
    // Nothing ticked: Send is disabled.
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
      isNull,
    );
    await tester.tap(find.byType(Checkbox).at(2)); // Nasr header (0 = all)
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Send'),
      ),
    );
    await tester.pumpAndSettle();
    final calls = dio.requestLog
        .where((c) => c['path'] == ApiEndpoints.submitTransfer)
        .toList();
    expect(calls, hasLength(1));
    final body = calls.single['data'] as Map<String, dynamic>;
    expect(body['target_warehouse'], 'Nasr - J');
    expect(body['lines'], [
      {'item_code': 'JAR-LOTUS', 'qty': 18.0},
      {'item_code': 'JAR-MANGO', 'qty': 2.0},
    ]);
  });

  Future<void> tickNasrAndSend(WidgetTester tester) async {
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Send'),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Map<String, dynamic>> transfers(MockDio dio) => dio.requestLog
      .where((c) => c['path'] == ApiEndpoints.submitTransfer)
      .toList();

  testWidgets('send asks for the duplicate check; confirm re-sends with it off', (
    tester,
  ) async {
    final dio = await _pump(tester, mock: _DupDio());
    await tickNasrAndSend(tester);
    expect(find.byType(PossibleDuplicateDialog), findsOneWidget);
    expect((transfers(dio).single['data'] as Map)['check_duplicates'], 1);

    await tester.tap(find.text('Send anyway'));
    await tester.pumpAndSettle();
    final calls = transfers(dio);
    expect(calls, hasLength(2));
    expect((calls.last['data'] as Map).containsKey('check_duplicates'), isFalse);
    expect(find.byType(PossibleDuplicateDialog), findsNothing);
  });

  testWidgets('cancelling the duplicate dialog sends nothing and keeps the tick', (
    tester,
  ) async {
    final dio = await _pump(tester, mock: _DupDio());
    await tickNasrAndSend(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(transfers(dio), hasLength(1));
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(2)).value, isTrue);
  });

  testWidgets('each branch column opens its own cartons without ticking it', (
    tester,
  ) async {
    await _pump(tester);
    for (final (warehouse, name) in [
      ('Dokki - J', 'Dokki'),
      ('Nasr - J', 'Nasr City'),
    ]) {
      await tester.tap(find.byKey(ValueKey('branch-cartons-$warehouse')));
      await tester.pumpAndSettle();
      final sheet = find.byType(PackingGuideSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.textContaining('· $name')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    }
    expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isFalse);
  });

  testWidgets('the open guide switches branch and shows that branch', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('branch-cartons-Dokki - J')));
    await tester.pumpAndSettle();
    final sheet = find.byType(PackingGuideSheet);
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.textContaining(text));
    expect(inSheet('16 jars'), findsOneWidget); // Dokki 12 + 4
    await tester.tap(find.byKey(const ValueKey('guide-branch-Nasr - J')));
    await tester.pumpAndSettle();
    expect(inSheet('· Nasr City'), findsOneWidget);
    expect(inSheet('20 jars'), findsOneWidget); // Nasr 18 + 2
  });

  testWidgets('a typed quantity shows in the cartons at once', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('One more').first); // Dokki 16 -> 17
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('branch-cartons-Dokki - J')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(PackingGuideSheet),
        matching: find.textContaining('17 jars'),
      ),
      findsOneWidget,
    );
  });
}
