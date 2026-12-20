import 'package:go_router/go_router.dart';

import '../../shared/layout/tab_workspace.dart';
import '../library/library_query.dart';
import 'presentation/campaigns_workspace.dart';

/// The campaign page of the Library: `/library/campaign/:id`. It is a sibling
/// of `/library` (see `libraryRoutes`) so on a wide window opening a campaign
/// swaps the detail without rebuilding the list. The list itself is
/// `/library?view=campaigns` (the Library screen draws it).
List<RouteBase> campaignsRoutes() => [
  GoRoute(
    path: '/library/campaign/:id',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'library',
      child: CampaignsWorkspace(
        query: LibraryQuery.fromParams({
          ...state.uri.queryParameters,
          'view': 'campaigns',
        }),
        selectedId: state.pathParameters['id'],
      ),
    ),
  ),
];
