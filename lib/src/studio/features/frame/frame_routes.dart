import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/studio_screen.dart';
import '../assets/presentation/asset_form_screens.dart';
import '../assets/presentation/asset_screen.dart';
import '../assets/presentation/library_screen.dart';
import '../assistant/assistant_routes.dart';
import '../calendar/presentation/calendar_screen.dart';
import '../calendar/presentation/drift_screen.dart';
import '../calendar/presentation/post_screen.dart';
import '../decisions/presentation/decision_screen.dart';
import '../ideas/presentation/my_ideas_screen.dart';
import '../notifications/presentation/notification_prefs_screen.dart';
import '../notifications/presentation/notifications_screen.dart';
import '../pieces/presentation/add_version_screen.dart';
import '../pieces/presentation/piece_screen.dart';
import '../pieces/presentation/pieces_screen.dart';
import '../pieces/state/pieces_view_state.dart';
import '../review/presentation/rate_feed_screen.dart';
import '../review/presentation/version_screen.dart';
import '../shell/more_routes.dart';
import '../shell/presentation/inbox_screen.dart';
import '../shell/presentation/more_screen.dart';
import '../shell/presentation/today_screen.dart';
import '../shoots/presentation/on_set_screen.dart';
import '../shoots/presentation/public_prep_screen.dart';
import '../shoots/presentation/shoot_edit_screen.dart';
import '../shoots/presentation/shoot_screen.dart';
import '../shoots/presentation/shoots_list_screen.dart';
import 'frame_shell.dart';

/// The route table of the new frame (spec section 2). Every tab mounts the
/// screens that exist today; the real screens replace them in later drops.
/// Old addresses reach these through `studioFrameRedirect`.
List<RouteBase> frameRoutes() => [
  // Above the shell: On set is full screen; the prep page is public.
  GoRoute(
    path: '/shoots/:id/on-set',
    builder: (_, state) => OnSetScreen(
      shootId: state.pathParameters['id']!,
      startShotId: state.uri.queryParameters['shot'],
    ),
  ),
  GoRoute(
    path: '/prep/:token',
    builder: (_, state) =>
        PublicPrepScreen(token: state.pathParameters['token']!),
  ),
  ...assistantRoutes(),
  StatefulShellRoute.indexedStack(
    builder: (_, _, shell) => FrameShellScaffold(navigationShell: shell),
    branches: [
      // 0 Today
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.today,
            builder: (_, _) => const StudioTodayScreen(),
          ),
        ],
      ),
      // 1 Review: the Inbox lists for now (To approve, Decisions, Ideas, Rate).
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/review',
            builder: (_, state) => _reviewQueue(state),
            routes: [
              GoRoute(
                path: 'v/:id',
                builder: (_, state) => VersionScreen(
                  versionId: state.pathParameters['id']!,
                  parentRoute: '/review',
                ),
              ),
              GoRoute(
                path: 'd/:id',
                builder: (_, state) =>
                    DecisionScreen(decisionId: state.pathParameters['id']!),
              ),
            ],
          ),
        ],
      ),
      // 2 Plan: the Calendar.
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/plan',
            builder: (_, _) => const CalendarScreen(),
            routes: [
              GoRoute(path: 'drift', builder: (_, _) => const DriftScreen()),
              GoRoute(
                path: 'post/:id',
                builder: (_, state) =>
                    PostScreen(postId: state.pathParameters['id']!),
              ),
            ],
          ),
        ],
      ),
      // 3 Make: the Pieces board, Shoots and My ideas.
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/make',
            builder: (_, _) =>
                const PiecesScreen(forceView: PiecesView.board),
            routes: [
              GoRoute(
                path: 'ideas',
                builder: (_, _) => const MyIdeasScreen(),
              ),
              GoRoute(
                path: 'piece/:id',
                builder: (_, state) =>
                    PieceScreen(pieceId: state.pathParameters['id']!),
                routes: [
                  GoRoute(
                    path: 'add-version',
                    builder: (_, state) => AddVersionScreen(
                      pieceId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: 'shoots',
                builder: (_, _) => const ShootsListScreen(),
                routes: [
                  // Before ':id', so "new" is not read as a shoot id.
                  GoRoute(
                    path: 'new',
                    builder: (_, _) => const ShootEditScreen(),
                  ),
                  GoRoute(
                    path: ':id',
                    builder: (_, state) =>
                        ShootScreen(shootId: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (_, state) => ShootEditScreen(
                          shootId: state.pathParameters['id']!,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      // 4 Library: every piece. The Pieces list already splits list | piece
      // on a wide window; the piece address stays under the tab.
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/library',
            builder: (_, _) => const PiecesScreen(forceView: PiecesView.list),
            routes: [
              GoRoute(
                path: 'piece/:id',
                builder: (_, state) =>
                    PieceScreen(pieceId: state.pathParameters['id']!),
              ),
              GoRoute(
                path: 'v/:id',
                builder: (_, state) => VersionScreen(
                  versionId: state.pathParameters['id']!,
                  parentRoute: '/library',
                ),
              ),
            ],
          ),
        ],
      ),
      // 5 More: the list, its screens, and the old Library as "Raw".
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.more,
            builder: (_, _) => const StudioMoreScreen(),
            routes: [
              ...moreRoutes(),
              GoRoute(
                path: 'notifications',
                builder: (_, _) => const NotificationsScreen(),
                routes: [
                  GoRoute(
                    path: 'settings',
                    builder: (_, _) => const NotificationPrefsScreen(),
                  ),
                ],
              ),
              GoRoute(
                path: 'raw',
                builder: (_, state) => LibraryScreen(
                  notInPiece: state.uri.queryParameters['not_in_piece'] == '1',
                ),
                routes: [
                  GoRoute(
                    path: 'new',
                    builder: (_, _) => const AssetAddScreen(),
                  ),
                  GoRoute(
                    path: ':id',
                    builder: (_, state) =>
                        AssetScreen(assetId: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (_, state) => AssetEditScreen(
                          assetId: state.pathParameters['id']!,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  ),
];

Widget _reviewQueue(GoRouterState state) {
  switch (state.uri.queryParameters['queue']) {
    case 'decisions':
      return const StudioInboxScreen(initialIndex: 1);
    case 'ideas':
      return const StudioInboxScreen(initialIndex: 2);
    case 'rate':
      return const RateFeedScreen(parentRoute: '/review');
    default:
      return const StudioInboxScreen(initialIndex: 0);
  }
}
