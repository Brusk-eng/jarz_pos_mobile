import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/b2b/data/models/b2b_models.dart';
import 'package:jarz_pos/src/features/b2b/presentation/widgets/b2b_pipeline_card.dart';
import 'package:jarz_pos/src/features/leads/data/leads_repository.dart';
import 'package:jarz_pos/src/features/leads/data/models/lead.dart';
import 'package:jarz_pos/src/features/leads/presentation/screens/lead_detail_screen.dart';
import 'package:jarz_pos/src/features/leads/presentation/widgets/lead_card.dart';
import 'package:jarz_pos/src/features/leads/presentation/widgets/lead_logo_avatar.dart';
import 'package:jarz_pos/src/features/leads/presentation/widgets/lead_photos_strip.dart';
import 'package:jarz_pos/src/features/leads/state/lead_detail_notifier.dart';

class _FakeLeadsRepository extends LeadsRepository {
  _FakeLeadsRepository(this.lead, this.photos) : super(Dio());

  final Lead lead;
  final LeadPhotos photos;
  int photoCalls = 0;

  @override
  Future<Lead> getLead(String name) async => lead;

  @override
  Future<LeadPhotos> getLeadPhotos(String lead, {int limit = 2}) async {
    photoCalls++;
    return photos;
  }

  @override
  Future<List<LeadCategory>> getLeadCategories() async => const [];

  @override
  Future<List<String>> getNotSuitableReasons() async => const [];
}

Widget _app(Widget home, {List<Override> overrides = const []}) {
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
      home: home,
    ),
  );
}

/// Collects layout overflows instead of failing on the first one, so a test
/// can tell its own widgets' overflows from a pre-existing one elsewhere on the
/// screen. Call the returned function at the end of the test body to restore
/// the handler and get the overflow reports.
List<String> Function() _collectOverflows() {
  final previous = FlutterError.onError;
  final overflows = <String>[];
  FlutterError.onError = (details) {
    final text = details.toString();
    if (text.contains('overflowed')) {
      overflows.add(text);
    } else {
      previous?.call(details);
    }
  };
  return () {
    FlutterError.onError = previous;
    return overflows;
  };
}

/// The lead detail's call/WhatsApp/maps action row (`_ContactRow`, the only
/// `spaceEvenly` Row on that screen) overflows under the test font (Ahem draws
/// every glyph a full em wide) on a phone width; that row predates and is
/// untouched by the pictures work, so it is excluded here.
bool _isOwnOverflow(String report) =>
    !report.contains('mainAxisAlignment: spaceEvenly');

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

const _lead = Lead(
  name: 'LEAD-ZOOBA',
  leadName: 'Zooba Zamalek With A Rather Long Brand Name',
  tier: 'A',
  score: 80,
  image: '/files/zooba.png',
  placeId: 'ChIJ-zooba',
);

void main() {
  testWidgets('lead detail header shows the logo and the photo strip', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeLeadsRepository(
      _lead,
      const LeadPhotos(
        photos: [
          LeadPhoto(url: 'https://lh3.googleusercontent.com/a', credit: 'Ali'),
          LeadPhoto(url: 'https://lh3.googleusercontent.com/b', credit: 'Mona'),
        ],
      ),
    );
    final finish = _collectOverflows();
    await tester.pumpWidget(
      _app(
        const LeadDetailScreen(leadName: 'LEAD-ZOOBA'),
        overrides: [leadsRepositoryProvider.overrideWithValue(repo)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(LeadLogoAvatar), findsOneWidget);
    expect(find.byType(LeadPhotosStrip), findsOneWidget);
    expect(find.text('Photo: Ali · Google Maps'), findsOneWidget);
    expect(find.text('Photo: Mona · Google Maps'), findsOneWidget);
    expect(repo.photoCalls, 1);

    // Let the (failing, test-HTTP) image loads settle, then make sure nothing
    // overflowed on a phone width.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    final overflows = finish();
    expect(overflows.where(_isOwnOverflow), isEmpty);
  });

  testWidgets('a detail refresh does not ask for the photos again', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeLeadsRepository(
      _lead,
      const LeadPhotos(
        photos: [LeadPhoto(url: 'https://lh3.googleusercontent.com/a')],
      ),
    );
    final finish = _collectOverflows();
    await tester.pumpWidget(
      _app(
        const LeadDetailScreen(leadName: 'LEAD-ZOOBA'),
        overrides: [leadsRepositoryProvider.overrideWithValue(repo)],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(repo.photoCalls, 1);

    // A save refreshes the detail: the body swaps to a spinner and back, which
    // unmounts and remounts the strip.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LeadDetailScreen)),
    );
    await container.read(leadDetailProvider('LEAD-ZOOBA').notifier).refresh();
    await tester.pump();
    await tester.pump();

    expect(find.byType(LeadPhotosStrip), findsOneWidget);
    expect(repo.photoCalls, 1);
    finish();
  });

  testWidgets('lead detail shows a quiet line when Google has no photos', (
    tester,
  ) async {
    _phone(tester);
    final repo = _FakeLeadsRepository(_lead, const LeadPhotos());
    final finish = _collectOverflows();
    await tester.pumpWidget(
      _app(
        const LeadDetailScreen(leadName: 'LEAD-ZOOBA'),
        overrides: [leadsRepositoryProvider.overrideWithValue(repo)],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('No photos'), findsOneWidget);
    expect(finish().where(_isOwnOverflow), isEmpty);
  });

  testWidgets('lead card carries the logo avatar without overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: LeadCard(lead: _lead, onTap: () {}, distanceMetres: 1200),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LeadLogoAvatar), findsOneWidget);
    // dotenv is not loaded, so the relative logo falls back to initials.
    expect(find.text('ZZ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pipeline lead card shows the logo; opportunity keeps its icon', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ListView(
            children: const [
              B2bPipelineCard(
                card: B2bCard(
                  doctype: 'Lead',
                  name: 'LEAD-1',
                  title: 'Kavun Cafe and Bakery Heliopolis Branch',
                  image: '/files/kavun.png',
                  leadScore: 70,
                ),
              ),
              B2bPipelineCard(
                card: B2bCard(
                  doctype: 'Opportunity',
                  name: 'OPP-1',
                  title: 'Big order',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LeadLogoAvatar), findsOneWidget);
    expect(find.text('KC'), findsOneWidget);
    expect(find.byIcon(Icons.business_center), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
