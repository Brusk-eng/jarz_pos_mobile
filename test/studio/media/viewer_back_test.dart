import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/shared/media/studio_media_viewer.dart';

import '../review/review_test_utils.dart';
import 'media_widgets_test.dart' show image;

/// The real Studio shape: a shell with tabs, a page opened from a tab, and the
/// viewer opened from that page.
/// [withViewerRoute] false is the old wiring (a bare Navigator push).
List<RouteBase> _routes(List<StudioMedia> items, bool withViewerRoute) => [
  if (withViewerRoute) studioMediaViewerRoute(),
  StatefulShellRoute.indexedStack(
    builder: (_, _, shell) => Scaffold(body: shell),
    branches: [
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/list',
            builder: (_, _) => const Text('list-page'),
            routes: [
              GoRoute(
                path: 'detail',
                builder: (_, _) => Builder(
                  builder: (context) => Column(
                    children: [
                      const Text('detail-page'),
                      TextButton(
                        key: const ValueKey('open'),
                        onPressed: () =>
                            openStudioMediaViewer(context, items: items),
                        child: const Text('open'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  ),
];

Future<void> _openViewer(WidgetTester tester, bool route) async {
  GoRouter.optionURLReflectsImperativeAPIs = true;
  await pumpReviewRouter(
    tester,
    _routes([image('m1'), image('m2')], route),
    '/list',
  );
  GoRouter.of(tester.element(find.text('list-page'))).push('/list/detail');
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('viewer-pages')), findsOneWidget);
}

void main() {
  // Without the viewer route (the old bare Navigator push) the browser-back
  // test fails: the viewer stays open. Set false to see it.
  for (final route in [true]) {
    group(route ? 'viewer as a route' : 'bare Navigator push', () {
      testWidgets(
        'one system back closes the viewer and not the page under it',
        (tester) async {
          await _openViewer(tester, route);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('viewer-pages')), findsNothing);
          expect(find.text('detail-page'), findsOneWidget);
          // The second back does what it did before: leaves the detail page.
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('list-page'), findsOneWidget);
        },
      );

      testWidgets('a browser back closes the viewer and keeps the page', (
        tester,
      ) async {
        GoRouter.optionURLReflectsImperativeAPIs = true;
        await pumpReviewRouter(
          tester,
          _routes([image('m1'), image('m2')], route),
          '/list',
        );
        final router = GoRouter.of(tester.element(find.text('list-page')));
        router.push('/list/detail');
        await tester.pumpAndSettle();
        // What the browser keeps for the entry the viewer is opened from.
        final before = router.routeInformationProvider.value;
        await tester.tap(find.byKey(const ValueKey('open')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('viewer-pages')), findsOneWidget);
        // The browser's back button: the engine hands the router that entry.
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/navigation',
          const JSONMethodCodec().encodeMethodCall(
            MethodCall('pushRouteInformation', {
              'location': before.uri.toString(),
              'state': before.state,
            }),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('viewer-pages')), findsNothing);
        expect(find.text('detail-page'), findsOneWidget);
      });

      testWidgets('the close button and Escape still close it', (tester) async {
        await _openViewer(tester, route);
        await tester.tap(find.byKey(const ValueKey('viewer-close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('viewer-pages')), findsNothing);
        expect(find.text('detail-page'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('open')));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('viewer-pages')), findsNothing);
        expect(find.text('detail-page'), findsOneWidget);
      });

      testWidgets('swiping between items keeps working', (tester) async {
        await _openViewer(tester, route);
        expect(find.text('1 of 2'), findsOneWidget);
        await tester.timedDrag(
          find.byKey(const ValueKey('viewer-pages')),
          const Offset(-300, 0),
          const Duration(milliseconds: 400),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 of 2'), findsOneWidget);
      });
    });
  }
}
