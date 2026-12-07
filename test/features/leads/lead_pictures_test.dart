import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/b2b/data/models/b2b_models.dart';
import 'package:jarz_pos/src/features/leads/data/leads_repository.dart';
import 'package:jarz_pos/src/features/leads/data/models/lead.dart';
import 'package:jarz_pos/src/features/leads/presentation/widgets/lead_logo_avatar.dart';
import 'package:jarz_pos/src/features/leads/presentation/widgets/lead_photos_strip.dart';

/// Records every photo lookup so a test can prove the strip skipped one.
class _FakeLeadsRepository extends LeadsRepository {
  _FakeLeadsRepository(this._photos) : super(Dio());

  final Future<LeadPhotos> Function() _photos;
  final List<String> photoCalls = [];

  @override
  Future<LeadPhotos> getLeadPhotos(String lead, {int limit = 2}) {
    photoCalls.add(lead);
    return _photos();
  }
}

Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

Future<_FakeLeadsRepository> _pumpStrip(
  WidgetTester tester,
  Future<LeadPhotos> Function() photos, {
  String? placeId = 'ChIJ-place',
}) async {
  final repo = _FakeLeadsRepository(photos);
  await tester.pumpWidget(
    _wrap(
      SizedBox(
        width: 360,
        child: LeadPhotosStrip(leadName: 'LEAD-1', placeId: placeId),
      ),
      overrides: [leadsRepositoryProvider.overrideWithValue(repo)],
    ),
  );
  return repo;
}

void main() {
  group('Lead model pictures', () {
    test('parses image and custom_place_id', () {
      final lead = Lead.fromJson({
        'name': 'LEAD-1',
        'lead_name': 'Zooba',
        'image': '/files/zooba.png',
        'custom_place_id': 'ChIJ123',
      });
      expect(lead.image, '/files/zooba.png');
      expect(lead.placeId, 'ChIJ123');
      // Round-trips under the wire keys, so the Hive cache keeps them.
      final json = lead.toJson();
      expect(json['image'], '/files/zooba.png');
      expect(json['custom_place_id'], 'ChIJ123');
    });

    test('missing keys (older server / old Hive cache) decode to null', () {
      final lead = Lead.fromJson({'name': 'LEAD-2', 'lead_name': 'Old'});
      expect(lead.image, isNull);
      expect(lead.placeId, isNull);
    });

    test('a cached catalog encoded before the fields existed still loads', () {
      // The exact shape the leads Hive cache held before this change.
      final cached = jsonEncode([
        {'name': 'LEAD-3', 'lead_name': 'Cached', 'score': 70, 'tier': 'A'},
      ]);
      final leads = (jsonDecode(cached) as List)
          .map((e) => Lead.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(leads.single.leadName, 'Cached');
      expect(leads.single.image, isNull);
    });

    test('explicit nulls decode to null', () {
      final lead = Lead.fromJson({
        'name': 'LEAD-4',
        'image': null,
        'custom_place_id': null,
      });
      expect(lead.image, isNull);
      expect(lead.placeId, isNull);
    });
  });

  group('B2bCard pictures', () {
    test('parses image on a pipeline card', () {
      final pipeline = B2bPipeline.fromJson({
        'stages': ['Lead'],
        'columns': {
          'Lead': [
            {
              'doctype': 'Lead',
              'name': 'LEAD-1',
              'title': 'Zooba',
              'image': '/files/zooba.png',
            },
            {'doctype': 'Lead', 'name': 'LEAD-2', 'title': 'No logo'},
          ],
        },
      });
      final cards = pipeline.columns['Lead']!;
      expect(cards[0].image, '/files/zooba.png');
      expect(cards[1].image, isNull);
    });
  });

  group('LeadPhotos parsing', () {
    test('parses photos and drops rows without a url', () {
      final result = LeadPhotos.fromJson({
        'photos': [
          {
            'url': 'https://lh3.googleusercontent.com/a',
            'width': 800,
            'height': '600',
            'credit': 'Ali',
          },
          {'url': '', 'credit': 'Nobody'},
          'not a map',
        ],
        'reason': null,
      });
      expect(result.photos, hasLength(1));
      expect(result.photos.single.width, 800);
      expect(result.photos.single.height, 600);
      expect(result.photos.single.aspectRatio, closeTo(800 / 600, 1e-9));
      expect(result.photos.single.credit, 'Ali');
      expect(result.reason, isNull);
    });

    test('reads the reason and classifies it', () {
      expect(
        LeadPhotos.fromJson({
          'photos': [],
          'reason': 'no_place_id',
        }).isNotConfigured,
        isTrue,
      );
      expect(
        LeadPhotos.fromJson({
          'photos': [],
          'reason': 'no_api_key',
        }).isNotConfigured,
        isTrue,
      );
      final err = LeadPhotos.fromJson({'reason': 'google_error'});
      expect(err.isError, isTrue);
      expect(err.photos, isEmpty);
    });
  });

  group('Lead logo helpers', () {
    test('initials take the first letter of the first two words', () {
      expect(leadInitials('Café Corniche Zamalek'), 'CC');
      expect(leadInitials('zooba'), 'Z');
      expect(leadInitials('   '), '');
      expect(leadInitials('كافيه النيل'), 'كا');
    });

    test('a relative path with no base URL is not loadable', () {
      // dotenv is not loaded in unit tests, so there is no ERP_BASE_URL.
      expect(leadImageUrl('/files/x.png'), '');
      expect(leadImageUrl(null), '');
      expect(leadImageUrl('  '), '');
    });

    test('an absolute URL passes through', () {
      expect(
        leadImageUrl('https://erp.example.com/files/x.png'),
        'https://erp.example.com/files/x.png',
      );
    });
  });

  group('LeadLogoAvatar', () {
    testWidgets('shows initials when there is no image', (tester) async {
      await tester.pumpWidget(
        _wrap(const LeadLogoAvatar(image: null, name: 'Zooba Cafe')),
      );
      expect(find.text('ZC'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('shows initials for an unresolvable relative image', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const LeadLogoAvatar(image: '/files/z.png', name: 'Zooba')),
      );
      expect(find.text('Z'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('falls back to initials when the logo fails to load', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const LeadLogoAvatar(
            image: 'https://erp.example.com/files/missing.png',
            name: 'Kavun',
          ),
        ),
      );
      // While loading, the initials stand in.
      expect(find.text('K'), findsOneWidget);
      // The test HTTP client answers 400, which hits the errorBuilder.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.text('K'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows a shop icon when the name is blank', (tester) async {
      await tester.pumpWidget(
        _wrap(const LeadLogoAvatar(image: null, name: '')),
      );
      expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);
    });
  });

  group('LeadPhotosStrip states', () {
    testWidgets('loading shows a placeholder', (tester) async {
      final completer = Completer<LeadPhotos>();
      await _pumpStrip(tester, () => completer.future);
      expect(find.byKey(const ValueKey('lead-photos-loading')), findsOneWidget);
      completer.complete(const LeadPhotos());
      await tester.pump();
    });

    testWidgets('photos render with the Google attribution', (tester) async {
      final repo = await _pumpStrip(
        tester,
        () async => const LeadPhotos(
          photos: [
            LeadPhoto(
              url: 'https://lh3.googleusercontent.com/a',
              credit: 'Ali',
            ),
            LeadPhoto(url: 'https://lh3.googleusercontent.com/b', credit: ''),
          ],
        ),
      );
      await tester.pump();
      expect(find.text('Photo: Ali · Google Maps'), findsOneWidget);
      expect(find.text('Photo: Google Maps'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));
      expect(repo.photoCalls, ['LEAD-1']);
      // Let the (failing) test-HTTP image loads settle before teardown.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a photo opens it larger with the attribution', (
      tester,
    ) async {
      await _pumpStrip(
        tester,
        () async => const LeadPhotos(
          photos: [
            LeadPhoto(
              url: 'https://lh3.googleusercontent.com/a',
              credit: 'Ali',
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Venue photo'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      // Once under the strip, once under the enlarged photo.
      expect(find.text('Photo: Ali · Google Maps'), findsNWidgets(2));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    });

    testWidgets('no photos shows a quiet line', (tester) async {
      await _pumpStrip(tester, () async => const LeadPhotos());
      await tester.pump();
      expect(find.text('No photos'), findsOneWidget);
    });

    testWidgets('no linked place / no key shows nothing', (tester) async {
      await _pumpStrip(
        tester,
        () async => const LeadPhotos(reason: LeadPhotos.reasonNoApiKey),
      );
      await tester.pump();
      expect(find.text('No photos'), findsNothing);
      expect(find.text('Photos unavailable right now'), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('google_error shows a quiet unavailable line', (tester) async {
      await _pumpStrip(
        tester,
        () async => const LeadPhotos(reason: LeadPhotos.reasonGoogleError),
      );
      await tester.pump();
      expect(find.text('Photos unavailable right now'), findsOneWidget);
    });

    testWidgets('a failed request shows a quiet unavailable line', (
      tester,
    ) async {
      await _pumpStrip(tester, () async => throw Exception('offline'));
      await tester.pump();
      expect(find.text('Photos unavailable right now'), findsOneWidget);
    });

    testWidgets('a lead with no place id never makes the billed request', (
      tester,
    ) async {
      final repo = await _pumpStrip(
        tester,
        () async => const LeadPhotos(),
        placeId: null,
      );
      await tester.pump();
      expect(repo.photoCalls, isEmpty);
      expect(find.text('No photos'), findsNothing);
    });

    testWidgets('Arabic locale localises the attribution', (tester) async {
      final repo = _FakeLeadsRepository(
        () async => const LeadPhotos(
          photos: [
            LeadPhoto(
              url: 'https://lh3.googleusercontent.com/a',
              credit: 'Ali',
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [leadsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            locale: const Locale('ar'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: LeadPhotosStrip(leadName: 'LEAD-1', placeId: 'ChIJ'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('صورة: Ali · Google Maps'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    });
  });
}
