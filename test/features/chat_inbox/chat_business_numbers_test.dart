// WhatsApp branch numbers in the chat inbox: model parsing, local filter
// matching, the tile badge and the by-number metrics.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/widgets/chat_conversation_tile.dart';
import 'package:jarz_pos/src/features/chat_inbox/state/chat_providers.dart';

ChatConversationSummary _s({
  String channel = 'WhatsApp',
  String? number,
  String? label,
}) =>
    ChatConversationSummary.fromJson({
      'name': 'C-1',
      'channel': channel,
      'contact_name': 'Sara',
      'status': 'Open',
      if (number != null) 'business_number': number,
      if (label != null) 'business_number_label': label,
      if (number != null) 'business_branch': 'Dokki POS',
    });

void main() {
  group('summary parsing', () {
    test('reads the three keys', () {
      final s = _s(number: 'WA-DOKKI', label: 'Dokki branch');
      expect(s.businessNumber, 'WA-DOKKI');
      expect(s.businessNumberLabel, 'Dokki branch');
      expect(s.businessBranch, 'Dokki POS');
      expect(s.isBranchNumber, isTrue);
      expect(s.businessNumberDisplay, 'Dokki branch');
    });

    test('old backend: keys missing means main number', () {
      final s = _s();
      expect(s.businessNumber, isNull);
      expect(s.isBranchNumber, isFalse);
      expect(s.businessNumberDisplay, isNull);
    });

    test('survives copyWith and inheritMediaInfo', () {
      final s = _s(number: 'WA-DOKKI', label: 'Dokki');
      expect(s.copyWith(unreadCount: 3).businessNumber, 'WA-DOKKI');
      expect(s.inheritMediaInfo(s).businessNumberLabel, 'Dokki');
    });

    test('business number rows', () {
      final n = ChatBusinessNumber.fromJson({
        'name': 'main',
        'label': 'Main',
        'is_main': true,
        'enabled': true,
      });
      expect(n.isMain, isTrue);
      final b = ChatBusinessNumber.fromJson({
        'name': 'WA-DOKKI',
        'label': 'Dokki',
        'display_phone_number': '+20 100',
        'pos_profile': 'Dokki POS',
        'is_main': false,
        'enabled': false,
      });
      expect(b.isMain, isFalse);
      expect(b.enabled, isFalse);
      expect(b.posProfile, 'Dokki POS');
    });
  });

  group('filter matching', () {
    const all = ChatInboxFilter(segment: ChatInboxSegment.all);
    const main = ChatInboxFilter(
      segment: ChatInboxSegment.all,
      businessNumber: 'main',
    );
    const dokki = ChatInboxFilter(
      segment: ChatInboxSegment.all,
      businessNumber: 'WA-DOKKI',
    );
    final mainChat = _s();
    final dokkiChat = _s(number: 'WA-DOKKI', label: 'Dokki');
    final igChat = _s(channel: 'Instagram');

    test('no number matches everything', () {
      for (final c in [mainChat, dokkiChat, igChat]) {
        expect(chatSummaryMatchesFilter(c, all, null), isTrue);
      }
    });

    test('main matches only WhatsApp chats without a branch number', () {
      expect(chatSummaryMatchesFilter(mainChat, main, null), isTrue);
      expect(chatSummaryMatchesFilter(dokkiChat, main, null), isFalse);
      expect(chatSummaryMatchesFilter(igChat, main, null), isFalse);
    });

    test('a name matches by equality', () {
      expect(chatSummaryMatchesFilter(dokkiChat, dokki, null), isTrue);
      expect(chatSummaryMatchesFilter(mainChat, dokki, null), isFalse);
    });

    test('equality and copyWith', () {
      expect(main == main.copyWith(), isTrue);
      expect(main == all, isFalse);
      expect(main.copyWith(clearBusinessNumber: true), all);
    });
  });

  group('tile badge', () {
    Future<void> pump(WidgetTester tester, ChatConversationSummary s) {
      return tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatConversationTile(
            summary: s,
            now: DateTime(2026, 12, 4),
            onTap: () {},
          ),
        ),
      ));
    }

    testWidgets('shown for a branch number only', (tester) async {
      await pump(tester, _s(number: 'WA-DOKKI', label: 'Dokki'));
      expect(find.byKey(const ValueKey('chat-number-badge-C-1')),
          findsOneWidget);
      expect(find.textContaining('Dokki'), findsOneWidget);

      await pump(tester, _s());
      expect(find.byKey(const ValueKey('chat-number-badge-C-1')),
          findsNothing);
    });
  });

  group('metrics by_number', () {
    test('parses rows', () {
      final m = ChatMetrics.fromJson({
        'by_number': [
          {
            'business_number': 'main',
            'label': 'Main',
            'conversations': 10,
            'inbound': 40,
            'outbound_app': 30,
            'outbound_phone': 5,
            'unanswered': 2,
            'median_first_response_minutes': 4.5,
          },
          {'business_number': 'WA-DOKKI', 'conversations': 3},
        ],
      });
      expect(m.byNumber, hasLength(2));
      expect(m.byNumber.first.outboundApp, 30);
      expect(m.byNumber.first.outboundPhone, 5);
      expect(m.byNumber.first.medianFirstResponseMinutes, 4.5);
      expect(m.byNumber.last.label, 'WA-DOKKI');
      expect(m.byNumber.last.medianFirstResponseMinutes, isNull);
    });

    test('old backend: missing means empty', () {
      expect(ChatMetrics.fromJson({}).byNumber, isEmpty);
    });
  });
}
