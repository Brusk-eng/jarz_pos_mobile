import 'package:go_router/go_router.dart';

import 'presentation/assistant_history_screen.dart';
import 'presentation/assistant_screen.dart';

/// `/assistant` and `/assistant/history`: top-level, above the shell (the
/// composer sits at the bottom of the screen, where the tab bar would be).
/// `studio_router.dart` spreads these next to `assetsRoutes()`.
List<RouteBase> assistantRoutes() => [
  GoRoute(
    path: studioAssistantRoute,
    builder: (_, state) => StudioAssistantScreen(
      nudge: state.uri.queryParameters['nudge'],
      record: state.uri.queryParameters['record'],
    ),
    routes: [
      GoRoute(
        path: 'history',
        builder: (_, _) => const StudioAssistantHistoryScreen(),
      ),
    ],
  ),
];
