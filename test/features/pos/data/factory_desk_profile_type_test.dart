// Factory Desk (topic factory-desk): `profile_type` on `get_pos_profiles`, the
// desk keys on the factory config, the "Factory desk" badge, and the rule
// that an older server (no new keys) changes nothing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/branch_access/models/branch_access_models.dart';
import 'package:jarz_pos/src/features/pos/data/models/factory_fulfilment_config.dart';
import 'package:jarz_pos/src/features/pos/data/models/pos_profile_type.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/factory_desk_badge.dart';

import '../../../helpers/mock_services.dart';

const _profilesPath = '/api/method/jarz_pos.api.pos.get_pos_profiles';
const _configPath =
    '/api/method/jarz_pos.api.factory_fulfilment.get_factory_fulfilment_config';
const _deskSwitchPath =
    '/api/method/jarz_pos.api.factory_fulfilment.set_factory_desk_enabled';

void main() {
  group('PosProfileType.parse', () {
    test('reads the desk in any spelling, everything else as a branch', () {
      expect(PosProfileType.parse('Factory Desk'), PosProfileType.factoryDesk);
      expect(PosProfileType.parse('factory desk'), PosProfileType.factoryDesk);
      expect(PosProfileType.parse('factory_desk'), PosProfileType.factoryDesk);
      expect(PosProfileType.parse(' Factory  Desk '), PosProfileType.factoryDesk);
      expect(PosProfileType.parse('Branch'), PosProfileType.branch);
      expect(PosProfileType.parse(null), PosProfileType.branch);
      expect(PosProfileType.parse(''), PosProfileType.branch);
      expect(PosProfileType.parse('Factory'), PosProfileType.branch);
    });

    test('isFactoryDeskProfile and branchProfilesOf', () {
      const branch = {'name': 'Nasr city', 'profile_type': 'Branch'};
      const desk = {'name': 'Factory Desk', 'profile_type': 'Factory Desk'};
      const legacy = {'name': 'Old branch'};
      expect(isFactoryDeskProfile(desk), isTrue);
      expect(isFactoryDeskProfile(branch), isFalse);
      expect(isFactoryDeskProfile(legacy), isFalse);
      expect(isFactoryDeskProfile(null), isFalse);
      expect(
        branchProfilesOf(const [branch, desk, legacy]).map((p) => p['name']),
        ['Nasr city', 'Old branch'],
      );
    });
  });

  group('PosRepository.getPosProfiles', () {
    test('carries profile_type, and an older server reads as Branch', () async {
      final dio = MockDio()
        ..setResponse(
          _profilesPath,
          createSuccessResponse(
            data: [
              {'name': 'Nasr city', 'profile_type': 'Branch'},
              {'name': 'Factory Desk', 'profile_type': 'Factory Desk'},
              {'name': 'Maadi'},
              'Legacy',
            ],
          ),
        );
      final profiles = await PosRepository(dio).getPosProfiles();
      expect(profiles.map((p) => p['profile_type']), [
        'Branch',
        'Factory Desk',
        'Branch',
        'Branch',
      ]);
      expect(isFactoryDeskProfile(profiles[1]), isTrue);
    });
  });

  group('FactoryFulfilmentConfig desk keys', () {
    test('parsed when sent', () {
      final config = FactoryFulfilmentConfig.fromJson({
        'enabled': true,
        'warehouse': 'Finished Goods - J',
        'allowed': 1,
        'can_configure': true,
        'desk_enabled': 1,
        'desk_profile': 'Factory Desk',
        'desk_member': true,
      });
      expect(config.deskSupported, isTrue);
      expect(config.deskEnabled, isTrue);
      expect(config.deskProfile, 'Factory Desk');
      expect(config.deskMember, isTrue);
      expect(config.canBookOnDesk, isTrue);
      expect(config.shipFromFactorySwitchRetired, isTrue);
      // Round trip keeps them.
      final again = FactoryFulfilmentConfig.fromJson(config.toJson());
      expect(again.deskProfile, 'Factory Desk');
      expect(again.canBookOnDesk, isTrue);
    });

    test('an older server sends none: desk hidden, phase 1 unchanged', () {
      final config = FactoryFulfilmentConfig.fromJson({
        'enabled': true,
        'warehouse': 'Finished Goods - J',
        'allowed': true,
      });
      expect(config.deskSupported, isFalse);
      expect(config.deskEnabled, isFalse);
      expect(config.canBookOnDesk, isFalse);
      expect(config.shipFromFactorySwitchRetired, isFalse);
      expect(config.isAvailable, isTrue);
      expect(config.toJson().containsKey('desk_enabled'), isFalse);
    });

    test('booking needs the desk on, named, and this user a member', () {
      FactoryFulfilmentConfig make({
        bool deskEnabled = true,
        String? deskProfile = 'Factory Desk',
        bool deskMember = true,
        bool allowed = true,
      }) => FactoryFulfilmentConfig(
        enabled: true,
        allowed: allowed,
        deskSupported: true,
        deskEnabled: deskEnabled,
        deskProfile: deskProfile,
        deskMember: deskMember,
      );
      expect(make().canBookOnDesk, isTrue);
      expect(make(deskEnabled: false).canBookOnDesk, isFalse);
      expect(make(deskProfile: null).canBookOnDesk, isFalse);
      expect(make(deskMember: false).canBookOnDesk, isFalse);
      expect(make(allowed: false).canBookOnDesk, isFalse);
    });

    test('the config request still parses desk keys from the server', () async {
      final dio = MockDio()
        ..setResponse(
          _configPath,
          createSuccessResponse(
            data: {
              'enabled': true,
              'allowed': true,
              'desk_enabled': true,
              'desk_profile': 'Factory Desk',
              'desk_member': 1,
            },
          ),
        );
      final config = await PosRepository(dio).getFactoryFulfilmentConfig();
      expect(config.canBookOnDesk, isTrue);
    });

    test('set_factory_desk_enabled posts 1/0 and returns the config', () async {
      final dio = MockDio()
        ..setResponse(
          _deskSwitchPath,
          createSuccessResponse(
            data: {'enabled': true, 'allowed': true, 'desk_enabled': false},
          ),
        );
      final config = await PosRepository(dio).setFactoryDeskEnabled(false);
      expect(dio.requestLog.single['data'], {'enabled': 0});
      expect(config.deskSupported, isTrue);
      expect(config.deskEnabled, isFalse);
    });
  });

  group('Branch Access', () {
    test('the desk is flagged from profile_type; others stay branches', () {
      final overview = BranchAccessOverview.fromJson({
        'branches': [
          {'pos_profile': 'Nasr city'},
          {'pos_profile': 'Factory Desk', 'profile_type': 'Factory Desk'},
        ],
      });
      expect(overview.branches[0].isFactoryDesk, isFalse);
      expect(overview.branches[1].isFactoryDesk, isTrue);
    });
  });

  group('FactoryDeskBadge', () {
    Widget app(Widget child, {Locale locale = const Locale('en')}) =>
        MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Center(child: child)),
        );

    testWidgets('renders the badge in English and Arabic', (tester) async {
      await tester.pumpWidget(app(const FactoryDeskBadge()));
      expect(find.text('Factory desk'), findsOneWidget);
      expect(find.byIcon(Icons.factory_outlined), findsOneWidget);

      await tester.pumpWidget(
        app(const FactoryDeskBadge(), locale: const Locale('ar')),
      );
      expect(find.text('مكتب المصنع'), findsOneWidget);
    });

    testWidgets('factoryDeskBadgeFor badges only the desk', (tester) async {
      expect(
        factoryDeskBadgeFor({'name': 'Nasr city', 'profile_type': 'Branch'}),
        isNull,
      );
      final badge = factoryDeskBadgeFor({
        'name': 'Factory Desk',
        'profile_type': 'Factory Desk',
      });
      expect(badge, isA<FactoryDeskBadge>());
      await tester.pumpWidget(app(badge!));
      expect(find.byKey(const ValueKey('factory-desk-badge')), findsOneWidget);
    });
  });
}
