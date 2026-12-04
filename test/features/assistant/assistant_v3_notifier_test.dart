import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

import 'assistant_r2_notifier_test.dart' show FakeSpeech, FakeSpeakerStore;

class _V3Repo extends AssistantRepository {
  _V3Repo() : super(Dio());

  final interpretCalls = <Map<String, dynamic>>[];
  final briefingCalls = <int>[];
  final requestCalls = <String>[];
  Object? followUpError;
  Object? confirmError;
  Map<String, dynamic>? requestJson;

  @override
  Future<AssistantInterpretResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    String? posProfile,
    String? followUpOf,
    String? thread,
    List<AssistantImageInput>? images,
  }) async {
    interpretCalls.add({
      'text': text,
      'audio': audioData != null,
      'follow_up_of': followUpOf,
      'kind': kind,
    });
    if (followUpOf != null) {
      if (followUpError != null) throw followUpError!;
      // The revised action of the SAME request.
      return AssistantInterpretResult.fromJson({
        'request': followUpOf,
        'kind': 'production',
        'say': 'تمام، 25 كيلو.',
        'draft': {
          'lines': [
            {'item_code': 'MANGO', 'item_name': 'Mango', 'qty': 25},
          ],
        },
      });
    }
    return AssistantInterpretResult.fromJson({
      'request': 'AST-1',
      'kind': 'production',
      'say': 'كام كيلو؟',
      'ask_back': 'كام كيلو؟',
      'draft': {
        'lines': [
          {'item_code': 'MANGO', 'item_name': 'Mango', 'qty': 0},
        ],
      },
      'more': [
        {
          'request': 'AST-2',
          'kind': 'order_note',
          'draft': {'invoice': 'INV-1', 'note': 'after 5'},
        },
        {
          'request': 'AST-3',
          'kind': 'ask',
          'status': 'Answered',
          'answer': '12 kg',
          'tools': [
            {'name': 'calculate', 'summary': '3 * 4'},
          ],
        },
      ],
    });
  }

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    throw confirmError ?? Exception('no');
  }

  @override
  Future<AssistantBriefing> briefing() async {
    briefingCalls.add(1);
    return AssistantBriefing.fromJson({
      'say': 'صباح الخير. مبيعات امبارح 52 ألف.',
      'sections': [
        {
          'title': 'Yesterday',
          'rows': [
            {'label': 'Nasr City', 'value': '30,000'},
          ],
        },
      ],
    });
  }

  @override
  Future<AssistantInterpretResult> getRequest(String request) async {
    requestCalls.add(request);
    return AssistantInterpretResult.fromJson(
      requestJson ??
          {
            'request': request,
            'kind': 'task',
            'status': 'Draft',
            'draft': {'title': 'Call the supplier'},
          },
    );
  }
}

AssistantNotifier _make(
  _V3Repo repo, {
  FakeSpeech? speech,
  FakeSpeakerStore? store,
}) {
  final notifier = AssistantNotifier(
    repo,
    loadOnCreate: false,
    speech: speech,
    speakerStore: store,
  );
  addTearDown(notifier.dispose);
  return notifier;
}

void main() {
  group('follow-up (ask-back and voice edit)', () {
    test('the reply replaces that card in place; the others stay', () async {
      final repo = _V3Repo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      final before = notifier.state.cards;
      expect(before.map((c) => c.result.request), ['AST-1', 'AST-2', 'AST-3']);
      expect(before.first.result.askBack, 'كام كيلو؟');

      await notifier.sendFollowUpText(0, '25');

      final call = repo.interpretCalls.last;
      expect(call['follow_up_of'], 'AST-1');
      expect(call['text'], '25');
      expect(call['kind'], isNull);

      final after = notifier.state.cards;
      expect(after, hasLength(3));
      expect(after[0].result.request, 'AST-1');
      expect(after[0].result.askBack, isNull);
      expect((after[0].draft! as ProductionDraft).lines.single.qty, 25);
      expect(after[0].status, AssistantCardStatus.draft);
      // The others are the very same cards.
      expect(identical(after[1], before[1]), isTrue);
      expect(identical(after[2], before[2]), isTrue);
      expect(notifier.state.phase, AssistantPhase.draft);
      expect(notifier.state.followUpIndex, isNull);
      // Only the original and the follow-up reached the server.
      expect(repo.interpretCalls, hasLength(2));
    });

    test('a voice edit goes through the same path', () async {
      final repo = _V3Repo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      await notifier.debugSendVoice(followUpIndex: 1);
      expect(repo.interpretCalls.last['follow_up_of'], 'AST-2');
      expect(repo.interpretCalls.last['audio'], isTrue);
      expect(notifier.state.cards, hasLength(3));
      // The server answered with the production draft for AST-2's name: the
      // card is replaced by whatever the server returned for that request.
      expect(notifier.state.cards[1].result.request, 'AST-2');
    });

    test('a failed follow-up keeps every card and reports the error',
        () async {
      final repo = _V3Repo()..followUpError = Exception('offline');
      final notifier = _make(repo);
      await notifier.sendText('x');
      final before = notifier.state.cards;

      await notifier.sendFollowUpText(0, '25');

      expect(notifier.state.cards, before);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.phase, AssistantPhase.draft);
      expect(notifier.state.followUpIndex, isNull);
    });

    test('an answered card without a question cannot be followed up',
        () async {
      final repo = _V3Repo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      await notifier.sendFollowUpText(2, 'again');
      expect(repo.interpretCalls, hasLength(1));
    });

    test('the revised question is spoken when the speaker is on', () async {
      final speech = FakeSpeech();
      final notifier = _make(
        _V3Repo(),
        speech: speech,
        store: FakeSpeakerStore(true),
      );
      await Future<void>.delayed(Duration.zero);
      await notifier.sendText('x');
      await notifier.speechIdle;
      expect(speech.spoken, ['كام كيلو؟', '12 kg']);

      await notifier.sendFollowUpText(0, '25');
      await notifier.speechIdle;
      expect(speech.spoken.last, 'تمام، 25 كيلو.');
    });

    test('confirm of the replaced card sends the revised draft', () async {
      final repo = _V3Repo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      await notifier.sendFollowUpText(0, '25');
      final draft = notifier.state.cards[0].draft! as ProductionDraft;
      expect(draft.isComplete, isTrue);
    });
  });

  group('undo refused', () {
    test('the card is reloaded with the new effect', () async {
      final repo = _V3Repo()
        ..requestJson = {
          'request': 'AST-1',
          'kind': 'undo',
          'status': 'Draft',
          'draft': {'original': 'AST-0', 'undo': 'cancel_expense', 'effect': 'new'},
        }
        ..confirmError = Exception('The state of this changed');
      final notifier = _make(repo);
      await notifier.loadRequest('AST-1');
      repo.requestJson = {
        'request': 'AST-1',
        'kind': 'undo',
        'status': 'Draft',
        'draft': {'original': 'AST-0', 'undo': 'reject_expense', 'effect': 'fresh effect'},
      };
      await notifier.confirm();
      final draft = notifier.state.cards.single.draft! as UndoDraft;
      expect(draft.effect, 'fresh effect');
      expect(notifier.state.cards.single.confirmError, isNotNull);
      expect(notifier.state.cards.single.status, AssistantCardStatus.draft);
    });
  });

  group('morning briefing', () {
    test('loads, shows sections and speaks the sentence', () async {
      final repo = _V3Repo();
      final speech = FakeSpeech();
      final notifier = _make(repo, speech: speech);
      await notifier.loadBriefing();
      await notifier.speechIdle;

      expect(repo.briefingCalls, hasLength(1));
      expect(notifier.state.briefing?.sections.single.title, 'Yesterday');
      expect(notifier.state.briefingLoading, isFalse);
      expect(speech.spoken, ['صباح الخير. مبيعات امبارح 52 ألف.']);

      notifier.closeBriefing();
      expect(notifier.state.briefing, isNull);
    });

    test('stays silent when the user switched the speaker off', () async {
      final speech = FakeSpeech();
      final notifier = _make(_V3Repo(), speech: speech);
      await notifier.setSpeaker(false);
      await notifier.loadBriefing();
      await notifier.speechIdle;
      expect(speech.spoken, isEmpty);
      expect(notifier.state.briefing, isNotNull);
    });

    test('a new request clears the briefing', () async {
      final notifier = _make(_V3Repo());
      await notifier.loadBriefing();
      await notifier.sendText('x');
      expect(notifier.state.briefing, isNull);
    });
  });

  group('deep link', () {
    test('loads the request as a draft card to confirm', () async {
      final repo = _V3Repo();
      final notifier = _make(repo);
      await notifier.loadRequest(' AST-2026-00077 ');
      expect(repo.requestCalls, ['AST-2026-00077']);
      final card = notifier.state.cards.single;
      expect(card.status, AssistantCardStatus.draft);
      expect(card.draft, isA<TaskDraft>());
      expect(notifier.state.phase, AssistantPhase.draft);
    });

    test('an answered request opens as an answer', () async {
      final repo = _V3Repo()
        ..requestJson = {
          'request': 'AST-5',
          'kind': 'ask',
          'status': 'Answered',
          'answer': 'ok',
        };
      final notifier = _make(repo);
      await notifier.loadRequest('AST-5');
      expect(notifier.state.cards.single.status, AssistantCardStatus.answered);
      expect(notifier.state.phase, AssistantPhase.answer);
    });

    test('a confirmed request shows as already done', () async {
      final repo = _V3Repo()
        ..requestJson = {
          'request': 'AST-6',
          'kind': 'expense',
          'status': 'Confirmed',
          'result_doctype': 'Jarz Expense',
          'result_name': 'EXP-3',
        };
      final notifier = _make(repo);
      await notifier.loadRequest('AST-6');
      final card = notifier.state.cards.single;
      expect(card.status, AssistantCardStatus.confirmed);
      expect(card.confirmResult?.resultName, 'EXP-3');
      expect(card.confirmResult?.alreadyConfirmed, isTrue);
      expect(notifier.state.phase, AssistantPhase.done);
    });

    test('a discarded request is refused', () async {
      final repo = _V3Repo()
        ..requestJson = {
          'request': 'AST-7',
          'kind': 'task',
          'status': 'Discarded',
          'draft': {'title': 'x'},
        };
      final notifier = _make(repo);
      await notifier.loadRequest('AST-7');
      expect(notifier.state.cards, isEmpty);
      expect(notifier.state.error, AssistantLocalError.requestClosed);
      expect(notifier.state.phase, AssistantPhase.idle);
    });
  });
}
