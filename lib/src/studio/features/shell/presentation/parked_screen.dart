import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../more_common.dart';

/// Parked: the pages the team does not use for now (founder's decision,
/// 20 Dec 2026). Nothing links here; the founder types `/more/parked`. Each
/// row opens a page that still works, so un-parking is one list in
/// `core/router/studio_parked.dart` plus putting its entry point back.
class StudioParkedScreen extends StatelessWidget {
  const StudioParkedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String tr(String en, String arabic) => ar ? arabic : en;
    final rows = <(IconData, String, String)>[
      (Icons.view_kanban_outlined, tr('Make', 'الشغل'), '/make'),
      (Icons.videocam_outlined, tr('Shoots', 'التصوير'), '/make/shoots'),
      (Icons.lightbulb_outline, tr('My ideas', 'أفكاري'), '/make/ideas'),
      (Icons.campaign_outlined, tr('Paid overview', 'الإعلانات'), '/more/paid'),
      (
        Icons.campaign_outlined,
        tr('Paid queue', 'طابور الإعلانات'),
        '/more/paid/queue',
      ),
      (
        Icons.campaign_outlined,
        tr('Paid results', 'نتايج الإعلانات'),
        '/more/paid/results',
      ),
      (Icons.insights_outlined, tr('Results', 'النتائج'), '/more/results'),
      (Icons.description_outlined, tr('Reports', 'التقارير'), '/more/reports'),
      (
        Icons.notifications_none,
        tr('Notifications', 'الإشعارات'),
        '/more/notifications',
      ),
      (
        Icons.notifications_outlined,
        tr('Notification settings', 'إعدادات الإشعارات'),
        '/more/notifications/settings',
      ),
    ];
    return ViewEditScaffold(
      title: tr('Parked', 'مركون'),
      parentRoute: '/more',
      showLanguageSwitch: true,
      body: MoreBody(
        child: ListView(
          key: const ValueKey('parked-list'),
          padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
          children: [
            Padding(
              padding: const EdgeInsets.all(StudioSpacing.gutter),
              child: Text(
                tr(
                  'Pages the team is not using for now. They still work.',
                  'صفحات الفريق مش بيستخدمها دلوقتي. لسه شغالة.',
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            for (final (icon, label, route) in rows)
              ListTile(
                key: ValueKey('parked-$route'),
                leading: Icon(icon, color: StudioColors.deepPlum),
                title: Text(label),
                trailing: Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left
                      : Icons.chevron_right,
                ),
                onTap: () => context.go(route),
              ),
          ],
        ),
      ),
    );
  }
}
