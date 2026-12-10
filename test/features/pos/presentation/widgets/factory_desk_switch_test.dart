// The Factory Desk on/off switch in the "Factory store" setting (topic
// factory-desk): confirm first, then `set_factory_desk_enabled`; a refusal is
// the server's own sentence; an older server shows no switch at all.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/pos/data/models/draft_cart.dart';
import 'package:jarz_pos/src/features/pos/data/models/factory_fulfilment_config.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/draft_cart_repository.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/factory_store_dialog.dart';
import 'package:jarz_pos/src/features/pos/state/pos_notifier.dart';

FactoryFulfilmentConfig _config({
  bool deskSupported = true,
  bool deskEnabled = false,
  bool canConfigure = true,
}) => FactoryFulfilmentConfig(
  enabled: true,
  warehouse: 'Finished Goods - J',
  allowed: true,
  canConfigure: canConfigure,
  warehouseOptions: const [
    FactoryWarehouseOption(
      name: 'Finished Goods - J',
      warehouseName: 'Finished Goods',
    ),
  ],
  deskSupported: deskSupported,
  deskEnabled: deskEnabled,
  deskProfile: deskSupported ? 'Factory Desk' : null,
  deskMember: deskSupported,
);

class _MemoryDraftRepository extends DraftCartRepository {
  @override
  Future<List<DraftCart>> loadAll() async => const [];
}

class _FakeRepository extends PosRepository {
  _FakeRepository() : super(Dio());

  FactoryFulfilmentConfig config = _config();
  Object? deskError;
  final deskCalls = <bool>[];

  @override
  Future<FactoryFulfilmentConfig> getFactoryFulfilmentConfig() async => config;

  @override
  Future<FactoryFulfilmentConfig> setFactoryDeskEnabled(bool enabled) async {
    deskCalls.add(enabled);
    final error = deskError;
    if (error != null) throw error;
    config = _config(deskEnabled: enabled);
    return config;
  }
}

Future<void> _open(WidgetTester tester, _FakeRepository repo) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        posRepositoryProvider.overrideWithValue(repo),
        posNotifierProvider.overrideWith(
          (ref) => PosNotifier(repo, _MemoryDraftRepository()),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFactoryStoreDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

bool _switchValue(WidgetTester tester) => tester
    .widget<SwitchListTile>(find.byKey(const ValueKey('factory-desk-switch')))
    .value;

void main() {
  testWidgets('turns the desk on after a confirm', (tester) async {
    final repo = _FakeRepository();
    await _open(tester, repo);

    expect(find.text('Factory Desk'), findsWidgets);
    expect(_switchValue(tester), isFalse);

    await tester.tap(find.byKey(const ValueKey('factory-desk-switch')));
    await tester.pumpAndSettle();
    // Nothing is sent before the confirm.
    expect(repo.deskCalls, isEmpty);
    expect(find.textContaining('Turn the Factory Desk on?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('factory-desk-confirm')));
    await tester.pumpAndSettle();

    expect(repo.deskCalls, [true]);
    expect(_switchValue(tester), isTrue);
    expect(find.text('Factory Desk is on'), findsOneWidget);
  });

  testWidgets('cancelling the confirm sends nothing', (tester) async {
    final repo = _FakeRepository();
    await _open(tester, repo);

    await tester.tap(find.byKey(const ValueKey('factory-desk-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();

    expect(repo.deskCalls, isEmpty);
    expect(_switchValue(tester), isFalse);
  });

  testWidgets('shows the server refusal as-is when turning it off', (
    tester,
  ) async {
    final repo = _FakeRepository()
      ..config = _config(deskEnabled: true)
      ..deskError = Exception(
        '3 desk orders are not dispatched yet. Dispatch them first.',
      );
    await _open(tester, repo);
    expect(_switchValue(tester), isTrue);

    await tester.tap(find.byKey(const ValueKey('factory-desk-switch')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Turn the Factory Desk off?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('factory-desk-confirm')));
    await tester.pumpAndSettle();

    expect(repo.deskCalls, [false]);
    expect(
      find.text('3 desk orders are not dispatched yet. Dispatch them first.'),
      findsOneWidget,
    );
    expect(_switchValue(tester), isTrue);
  });

  testWidgets('an older server (no desk keys) shows no switch', (tester) async {
    final repo = _FakeRepository()..config = _config(deskSupported: false);
    await _open(tester, repo);

    expect(find.byKey(const ValueKey('factory-desk-switch')), findsNothing);
    // The phase-1 store picker is still there.
    expect(find.byKey(const ValueKey('factory-store-current')), findsOneWidget);
  });
}
