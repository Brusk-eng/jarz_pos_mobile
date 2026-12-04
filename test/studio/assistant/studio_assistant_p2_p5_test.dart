import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_speech.dart';
import 'package:jarz_pos/src/studio/features/assistant/state/assistant_notifier.dart';

import 'studio_assistant_test.dart'
    show FakeRepo, action, notifier, pumpAssistant, st;

const founderKinds = {
  'idea': true,
  'ask': true,
  'briefing': true,
  'approve': true,
  'send_back': true,
  'decide': true,
  'idea_keep': true,
  'idea_drop': true,
  'paid': true,
  'caption': true,
  'script': true,
  'study': true,
  'piece_new': true,
  'results_read': true,
};

Map<String, dynamic> approveDraft() => {
  'version_id': 'P-1-v2',
  'piece_id': 'P-1',
  'piece_title': 'Mango reel',
  'stage': 'In review',
  'thumb': 'https://example.invalid/t.jpg',
  'video_url': 'https://example.invalid/v.mp4',
  'review_state': 'waiting',
  'base_modified': '2026-12-04 10:00:00',
  'second_confirm': true,
  'confirmed_twice': false,
};

StudioAssistantResult confirmedResult(String req, Map<String, dynamic> d) =>
    StudioAssistantResult.fromJson({
      'request': req,
      'kind': d['kind'] ?? 'approve',
      'status': 'Confirmed',
      'draft': d,
      'result_doctype': 'Studio Version',
      'result_name': 'P-1-v2',
    });

class FakeSpeech extends StudioAssistantSpeech {
  final spoken = <(String, String?)>[];
  @override
  Future<void> speak(String text, {String? lang}) async =>
      spoken.add((text, lang));
  @override
  Future<void> stop() async {}
}

void main() {
  group('models', () {
    test('bootstrap parses the new keys and tolerates their absence', () {
      final b = StudioAssistantBootstrap.fromJson({
        'lang': 'en',
        'brief_ready': true,
        'brief_week_ready': true,
        'second_confirm_kinds': ['approve'],
        'nudges': [
          {
            'id': 'N1',
            'nudge': 'post_due',
            'record': 'POST-1',
            'title': 'Post at 5',
            'prefill': {'text': 'caption for it', 'kind': 'caption'},
          },
        ],
      });
      expect(b.needsSecondConfirm('approve'), isTrue);
      expect(b.needsSecondConfirm('paid'), isFalse);
      expect(b.nudges.single.prefillText, 'caption for it');
      expect(b.briefingAllowed, isTrue);
      final e = StudioAssistantBootstrap.fromJson({});
      expect(e.nudges, isEmpty);
      expect(e.secondConfirmKinds, isEmpty);
      expect(e.briefReady, isFalse);
    });

    test('result carries lang and errorCode', () {
      final r = StudioAssistantResult.fromJson({
        'request': 'R',
        'lang': 'en',
        'status': 'Failed',
        'error_code': 'STALE',
      });
      expect(r.lang, 'en');
      expect(r.errorCode, 'STALE');
    });
  });

  group('mode sheet groups and gating', () {
    testWidgets('Founder sees every group, in order', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      for (final g in ['capture', 'plan', 'decide', 'create', 'ask']) {
        expect(find.byKey(ValueKey('mode-group-$g')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('mode-approve')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-caption')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-study')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-week')), findsOneWidget);
      // Not allowed by the server: not listed.
      expect(find.byKey(const ValueKey('mode-post_plan')), findsNothing);
    });

    testWidgets('a creator sees no Decide group', (tester) async {
      final repo = FakeRepo(
        kinds: {
          'idea': true,
          'task_done': true,
          'piece_move': true,
          'caption': true,
          'ask': true,
        },
      );
      await pumpAssistant(tester, repo);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mode-group-decide')), findsNothing);
      expect(find.byKey(const ValueKey('mode-approve')), findsNothing);
      expect(find.byKey(const ValueKey('mode-group-plan')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-week')), findsNothing);
    });

    testWidgets('Week review loads the week briefing', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('mode-week')));
      await tester.tap(find.byKey(const ValueKey('mode-week')));
      await tester.pumpAndSettle();
      expect(repo.briefings.single, startsWith('week/'));
    });
  });

  group('second confirm', () {
    testWidgets('approve needs the dialog; the second tap sends the flag', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds)
        ..extraBootstrap = {
          'second_confirm_kinds': ['approve'],
        };
      await pumpAssistant(tester, repo);
      repo.next = [action('R1', 'approve', approveDraft())];
      await notifier().sendText('approve the mango reel');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('review-state')), findsOneWidget);
      expect(find.byKey(const ValueKey('version-video')), findsOneWidget);
      repo.onConfirm = (req, d) => confirmedResult(req, d);
      await tester.drag(
        find.byKey(const ValueKey('assistant-list')),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('draft-confirm')));
      await tester.pumpAndSettle();
      // First tap: only the dialog, nothing sent.
      expect(find.byKey(const ValueKey('second-confirm')), findsOneWidget);
      expect(repo.calls, isNot(contains('confirm')));
      await tester.tap(find.byKey(const ValueKey('second-cancel')));
      await tester.pumpAndSettle();
      expect(repo.calls, isNot(contains('confirm')));
      await tester.tap(find.byKey(const ValueKey('draft-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('second-yes')));
      await tester.pumpAndSettle();
      expect(repo.confirmedDraft!['confirmed_twice'], true);
      expect(repo.confirmedDraft!['base_modified'], '2026-12-04 10:00:00');
      expect(notifier().card('R1')!.status, AssistantCardStatus.confirmed);
    });

    testWidgets('a kind outside the second-confirm list confirms at once', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'idea', {'title': 'x', 'flavour_ids': []}),
      ];
      await notifier().sendText('idea');
      await tester.pumpAndSettle();
      repo.onConfirm = (req, d) => confirmedResult(req, {...d, 'kind': 'idea'});
      await tester.drag(
        find.byKey(const ValueKey('assistant-list')),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('draft-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('second-confirm')), findsNothing);
      expect(repo.confirmedDraft!.containsKey('confirmed_twice'), isFalse);
    });

    testWidgets('STALE shows the message and keeps the card', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [action('R1', 'approve', approveDraft())];
      await notifier().sendText('approve');
      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'approve',
        'status': 'Failed',
        'error_code': 'STALE',
        'error': 'Changed by someone else after the card was made.',
        'draft': d,
      });
      await notifier().confirm('R1', twice: true);
      await tester.pumpAndSettle();
      final c = notifier().card('R1')!;
      expect(c.status, AssistantCardStatus.draft);
      expect(c.draft!['base_modified'], '2026-12-04 10:00:00');
      expect(
        find.text('Changed by someone else after the card was made.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('stale-hint')), findsOneWidget);
    });

    testWidgets('decide marks the recommended option', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'decide', {
          'decision_id': 'D-1',
          'question': 'Which hook?',
          'answer_kind': 'Option',
          'options': [
            {'index': 1, 'label': 'Slow', 'recommended': false},
            {'index': 2, 'label': 'Fast', 'recommended': true},
          ],
          'option_index': 2,
          'second_confirm': true,
        }),
      ];
      await notifier().sendText('decide');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recommended-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('recommended-1')), findsNothing);
    });
  });

  group('creative and results cards', () {
    testWidgets('caption: pick an option, then edit', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'caption', {
          'post_id': 'POST-1',
          'post_title': 'Mango reel post',
          'caption': 'Option one',
          'claims_used': ['C1'],
          'options': [
            {
              'text': 'Option one',
              'claims': ['C1'],
            },
            {
              'text': 'Option two',
              'claims': ['C2'],
            },
          ],
        }),
      ];
      await notifier().sendText('caption');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('caption-option-1')));
      await tester.pumpAndSettle();
      var d = notifier().card('R1')!.draft!;
      expect(d['caption'], 'Option two');
      expect(d['claims_used'], ['C2']);
      await tester.enterText(
        find.byKey(const ValueKey('f-caption')),
        'Option two, edited',
      );
      await tester.pump();
      d = notifier().card('R1')!.draft!;
      expect(d['caption'], 'Option two, edited');
    });

    testWidgets('results_read shows every number and the check warning', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      notifier().addPhotos([
        AssistantPhoto(bytes: Uint8List.fromList([1])),
      ]);
      repo.next = [
        action('R1', 'results_read', {
          'post_id': 'POST-1',
          'post_title': 'Mango reel post',
          'bucket': '72h',
          'from_photo': true,
          'numbers': {'views': 1200, 'reach': 900, 'likes': 80},
        }),
      ];
      await notifier().sendText('');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('results-check')), findsOneWidget);
      for (final k in [
        'views',
        'reach',
        'sends',
        'shares',
        'likes',
        'comments_count',
        'saves',
        'hold3_pct',
        'avg_watch_s',
        'reel_len_s',
      ]) {
        expect(find.byKey(ValueKey('num-$k')), findsOneWidget, reason: k);
      }
      await tester.enterText(find.byKey(const ValueKey('num-views')), '1300');
      await tester.pump();
      expect(notifier().card('R1')!.draft!['numbers']['views'], 1300);
    });
  });

  group('phase 5 and English', () {
    testWidgets('a nudge tap prefills the field', (tester) async {
      final repo = FakeRepo(kinds: founderKinds)
        ..extraBootstrap = {
          'brief_ready': true,
          'nudges': [
            {
              'id': 'N1',
              'nudge': 'post_due',
              'record': 'POST-1',
              'title': 'Post at 5 has no caption',
              'body': 'Mango reel',
              'prefill': {'text': 'write a caption for the mango post'},
            },
          ],
        };
      await pumpAssistant(tester, repo);
      expect(find.byKey(const ValueKey('brief-card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nudge-N1')));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('assistant-field')),
      );
      expect(field.controller!.text, 'write a caption for the mango post');
    });

    testWidgets('lang is sent on bootstrap, interpret and briefing', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo, locale: 'en');
      expect(repo.langs.first, 'en');
      repo.next = [
        action('R1', 'idea', {'title': 'x'}),
      ];
      await notifier().sendText('hi');
      expect(repo.langs.last, 'en');
      await notifier().loadBriefing(week: true);
      expect(repo.briefings.single, 'week/en');
    });

    testWidgets('Arabic app sends ar', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo, locale: 'ar');
      expect(repo.langs.first, 'ar');
    });

    testWidgets('replies are spoken in the voice of their lang', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      final speech = FakeSpeech();
      await pumpAssistant(
        tester,
        repo,
        extraOverrides: [
          studioAssistantSpeechProvider.overrideWithValue(speech),
        ],
      );
      notifier().setSpeaker(true);
      repo.next = [
        StudioAssistantResult.fromJson({
          'request': 'R1',
          'kind': 'ask',
          'status': 'Answered',
          'lang': 'en',
          'say': 'Two posts today',
          'thread': 'T',
        }),
      ];
      await notifier().sendText('what is up');
      await tester.pump();
      expect(speech.spoken.single, ('Two posts today', 'en'));
      expect(StudioAssistantSpeech.localeFor('en'), 'en-US');
      expect(StudioAssistantSpeech.localeFor('ar'), 'ar-EG');
      expect(st().speakerOn, isTrue);
    });
  });
}
