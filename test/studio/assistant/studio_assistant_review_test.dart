import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/write_refresh.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/studio/features/assistant/state/assistant_notifier.dart';
import 'package:jarz_pos/src/studio/features/decisions/data/decisions_repository.dart';

import '../helpers.dart';
import 'studio_assistant_p2_p5_test.dart' show founderKinds;
import 'studio_assistant_test.dart'
    show FakeRepo, action, container, notifier, pumpAssistant, st;

class RecordingApi extends FakeStudioApi {
  RecordingApi() : super(delay: Duration.zero);
  final seen = <String, (Duration?, Duration?)>{};
  @override
  Future<dynamic> callWith(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    seen[method] = (sendTimeout, receiveTimeout);
    return <String, dynamic>{'request': 'R', 'kind': 'idea', 'status': 'Draft'};
  }
}

class TimeoutUploader implements AssistantImageUploader {
  @override
  Future<String> upload(Uint8List bytes, String mime) =>
      Future.error(TimeoutException('upload'));
}

void main() {
  test(
    'assistant model calls get long timeouts, others keep the default',
    () async {
      final api = RecordingApi();
      final repo = StudioAssistantRepository(api);
      await repo.interpret(text: 'x');
      await repo.confirm('R', {});
      await repo.discard('R');
      const p = 'jarz_social.api.studio.assistant.';
      expect(api.seen['${p}interpret'], (
        const Duration(seconds: 120),
        const Duration(seconds: 150),
      ));
      expect(api.seen['${p}confirm'], (
        const Duration(seconds: 90),
        const Duration(seconds: 90),
      ));
      expect(api.seen['${p}discard'], (null, null));
    },
  );

  test('confirm refreshes calendar, review, decisions, paid and results', () {
    final l = studioWriteRefreshes['assistant.confirm']!;
    expect(l, contains(decisionProvider));
    expect(l.length, greaterThan(20));
  });

  group('lifecycle', () {
    testWidgets('leaving the screen drops a recording', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      notifier().debugSetRecording(5);
      await tester.pump();
      expect(st().phase, AssistantPhase.recording);
      await goTo(tester, container(tester), '/today');
      // The provider is disposed with the screen: a new read starts fresh.
      expect(st().phase, AssistantPhase.idle);
    });

    testWidgets('language switch reloads the bootstrap', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      final before = repo.langs.length;
      container(tester).read(studioLocaleProvider.notifier).state =
          const Locale('ar');
      await tester.pumpAndSettle();
      expect(repo.langs.length, before + 1);
      expect(repo.langs.last, 'ar');
    });

    testWidgets('the speaker setting survives a new conversation', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      notifier().setSpeaker(true);
      notifier().newConversation();
      expect(st().speakerOn, isTrue);
    });
  });

  group('sending and cards', () {
    testWidgets('a failed send does not undo what changed meanwhile', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'idea', {'title': 'x'}),
      ];
      await notifier().sendText('first');
      final gate = Completer<StudioAssistantResult>();
      repo.interpretHook = () => gate.future;
      final send = notifier().sendText('second');
      await tester.pump();
      await notifier().discard('R1');
      gate.completeError(StateError('boom'));
      await send;
      expect(notifier().card('R1')!.status, AssistantCardStatus.discarded);
      expect(st().phase, AssistantPhase.idle);
    });

    testWidgets('card buttons wait while a send is in flight', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'idea', {'title': 'x'}),
      ];
      await notifier().sendText('first');
      await tester.pumpAndSettle();
      final gate = Completer<StudioAssistantResult>();
      repo.interpretHook = () => gate.future;
      final send = notifier().sendText('second');
      await tester.pump();
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('draft-confirm')),
      );
      expect(confirm.onPressed, isNull);
      gate.completeError(StateError('x'));
      await send;
    });

    testWidgets('discard runs once and races no confirm', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'idea', {'title': 'x'}),
      ];
      await notifier().sendText('first');
      final gate = Completer<void>();
      repo.discardGate = gate.future;
      final a = notifier().discard('R1');
      final b = notifier().discard('R1');
      repo.onConfirm = (r, d) => throw StateError('must not confirm');
      await notifier().confirm('R1');
      gate.complete();
      await Future.wait([a, b]);
      expect(repo.calls.where((c) => c == 'discard').length, 1);
      expect(repo.calls, isNot(contains('confirm')));
    });

    testWidgets('confirmed_twice goes out but is never kept on the card', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'approve', {
          'version_id': 'v',
          'base_modified': '2026-12-04 10:00:00',
          'confirmed_twice': false,
        }),
      ];
      await notifier().sendText('approve');
      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'approve',
        'status': 'Failed',
        'error_code': 'STALE',
        'error': 'Changed.',
        'draft': {...d, 'confirmed_twice': false},
      });
      await notifier().confirm('R1', twice: true);
      expect(repo.confirmedDraft!['confirmed_twice'], true);
      expect(
        notifier().card('R1')!.draft!.containsKey('confirmed_twice'),
        isFalse,
      );
    });

    testWidgets('a failed confirm with no text shows a generic message', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo, locale: 'en');
      repo.next = [
        action('R1', 'idea', {'title': 'x'}),
      ];
      await notifier().sendText('idea');
      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'idea',
        'status': 'Failed',
        'draft': d,
      });
      await notifier().confirm('R1');
      await tester.pumpAndSettle();
      expect(find.text('That did not work.'), findsOneWidget);
    });

    testWidgets('a stored Posting request is read-only', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      repo.threadTurns = [
        action('R1', 'idea', {'title': 'x'}, status: 'Posting'),
      ];
      await pumpAssistant(tester, repo);
      await notifier().openThread('T');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('posting-R1')), findsOneWidget);
      expect(find.byKey(const ValueKey('draft-confirm')), findsNothing);
    });

    testWidgets('posted steps compare by the 80-character label', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      final long =
          'Edit the mango reel and send it to the founder for review '
          'before the end of the week please';
      repo.next = [
        StudioAssistantResult.fromJson({
          'request': 'R1',
          'kind': 'task',
          'status': 'Failed',
          'error': 'boom',
          'thread': 'T',
          'draft': {
            'tasks': [
              {'text': long},
              {'text': 'Other'},
            ],
          },
          'posted': [
            {
              'endpoint': 'today.task_create',
              'id': 'T-1',
              'label': long.substring(0, 80),
            },
          ],
        }),
      ];
      await notifier().sendText('x');
      await tester.pumpAndSettle();
      Finder dimmed(String key) => find.ancestor(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Opacity),
      );
      expect(dimmed('task-0'), findsOneWidget);
      expect(dimmed('task-1'), findsNothing);
    });

    testWidgets('a piece change swaps base_modified', (tester) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'piece_move', {
          'piece_id': 'OLD',
          'piece_title': 'Old',
          'to': 'Script',
          'base_modified': '2020-01-01 00:00:00',
        }),
      ];
      await notifier().sendText('move');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('f-piece')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-P-1')));
      await tester.pumpAndSettle();
      final d = notifier().card('R1')!.draft!;
      expect(d['piece_id'], 'P-1');
      expect(d['base_modified'], '2026-12-04 11:00:00');
    });
  });

  group('upload and links', () {
    testWidgets('an upload timeout is reported and never reaches confirm', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(
        tester,
        repo,
        extraOverrides: [
          assistantImageUploaderProvider.overrideWithValue(TimeoutUploader()),
        ],
      );
      repo.next = [
        action('R1', 'reference', {'title': 'r', 'has_screenshot': true}),
      ];
      notifier().addPhotos([
        AssistantPhoto(bytes: Uint8List.fromList([1])),
      ]);
      await notifier().sendText('save');
      await notifier().confirm('R1');
      expect(repo.calls, isNot(contains('confirm')));
      expect(notifier().card('R1')!.error, AssistantLocalError.uploadTimeout);
    });

    testWidgets('a nudge link that is not found refetches, then says so', (
      tester,
    ) async {
      final repo = FakeRepo(kinds: founderKinds);
      await pumpAssistant(tester, repo, locale: 'en');
      final c = container(tester);
      await goTo(tester, c, '/today');
      final before = repo.langs.length;
      await goTo(tester, c, '/assistant?nudge=post_due&record=GONE');
      await tester.pumpAndSettle();
      expect(repo.langs.length, greaterThan(before + 1));
      expect(find.textContaining('no longer open'), findsOneWidget);
    });
  });
}
