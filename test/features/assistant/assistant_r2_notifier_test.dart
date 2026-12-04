import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_speech.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

class FakeSpeech extends AssistantSpeech {
  final spoken = <String>[];
  int stops = 0;

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async => stops++;
}

class FakeSpeakerStore extends AssistantSpeakerStore {
  FakeSpeakerStore([this.value]);

  bool? value;

  @override
  Future<bool?> load() async => value;

  @override
  Future<void> save(bool enabled) async => value = enabled;
}

class MultiRepo extends AssistantRepository {
  MultiRepo() : super(Dio());

  final confirmCalls = <String>[];
  final discardCalls = <String>[];
  Set<String> failFor = {};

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
  }) async =>
      AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'task',
        'transcript': 'فكرني أكلم المورد وسجل إن العميل عايز بعد 5',
        'say': 'تمام، مهمة تكلم المورد. أأكدها؟',
        'draft': {'title': 'Call the supplier', 'assigned_to': 'me@x'},
        'more': [
          {
            'request': 'AST-2',
            'kind': 'order_note',
            'say': 'And a note on order 16826.',
            'draft': {
              'invoice': 'ACC-SINV-2026-16826',
              'note': 'delivery after 5',
            },
          },
          {
            'request': 'AST-3',
            'kind': 'business_question',
            'status': 'Answered',
            'answer': 'مبيعات النهاردة 12000',
            'say': 'مبيعات النهاردة 12000',
            'rows': [
              {'label': 'Total', 'value': '12000'},
            ],
          },
        ],
      });

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    confirmCalls.add(request);
    if (failFor.contains(request)) throw Exception('refused $request');
    return AssistantConfirmResult.fromJson({
      'ok': true,
      'request': request,
      'kind': draft.kind,
      'result_doctype': 'Doc',
      'result_name': 'DOC-$request',
    });
  }

  @override
  Future<void> discard(String request) async => discardCalls.add(request);
}

AssistantNotifier _make(
  MultiRepo repo, {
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
  group('several actions in one note', () {
    test('keeps N cards, in the order said', () async {
      final notifier = _make(MultiRepo());
      await notifier.sendText('x');
      final cards = notifier.state.cards;
      expect(cards.map((c) => c.result.kind),
          ['task', 'order_note', 'business_question']);
      expect(cards.map((c) => c.status), [
        AssistantCardStatus.draft,
        AssistantCardStatus.draft,
        AssistantCardStatus.answered,
      ]);
      expect(notifier.state.phase, AssistantPhase.draft);
      // The first action is still what the single-card views read.
      expect(notifier.state.result?.request, 'AST-1');
      expect(notifier.state.draft, isA<TaskDraft>());
    });

    test('confirming one card leaves the others untouched', () async {
      final repo = MultiRepo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      final second = notifier.state.cards[1].draft! as OrderNoteDraft;
      notifier.updateDraft(second.copyWith(note: 'edited'), index: 1);

      await notifier.confirm(index: 1);

      expect(repo.confirmCalls, ['AST-2']);
      final cards = notifier.state.cards;
      expect(cards[0].status, AssistantCardStatus.draft);
      expect(cards[1].status, AssistantCardStatus.confirmed);
      expect(cards[1].confirmResult?.resultName, 'DOC-AST-2');
      expect(cards[2].status, AssistantCardStatus.answered);
      // Another card still waits, so the screen stays on drafts.
      expect(notifier.state.phase, AssistantPhase.draft);

      await notifier.confirm(index: 0);
      expect(repo.confirmCalls, ['AST-2', 'AST-1']);
      expect(notifier.state.phase, AssistantPhase.done);
    });

    test('a failed card keeps its edits; the other card still confirms',
        () async {
      final repo = MultiRepo()..failFor = {'AST-1'};
      final notifier = _make(repo);
      await notifier.sendText('x');

      await notifier.confirm(index: 0);
      expect(notifier.state.cards[0].status, AssistantCardStatus.draft);
      expect(notifier.state.cards[0].confirmError.toString(), contains('refused'));
      expect(notifier.state.cards[1].confirmError, isNull);

      await notifier.confirm(index: 1);
      expect(notifier.state.cards[1].status, AssistantCardStatus.confirmed);
      expect(notifier.state.cards[0].confirmError, isNotNull);
    });

    test('an incomplete card is refused locally', () async {
      final repo = MultiRepo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      final first = notifier.state.cards[0].draft! as TaskDraft;
      notifier.updateDraft(first.copyWith(title: ''), index: 0);
      await notifier.confirm(index: 0);
      expect(repo.confirmCalls, isEmpty);
      expect(notifier.state.error, AssistantLocalError.draftIncomplete);
    });

    test('discarding cards one by one; the last one resets', () async {
      final repo = MultiRepo();
      final notifier = _make(repo);
      await notifier.sendText('x');
      await notifier.discard(index: 0);
      expect(repo.discardCalls, ['AST-1']);
      expect(notifier.state.cards[0].status, AssistantCardStatus.discarded);
      expect(notifier.state.phase, AssistantPhase.draft);
      await notifier.discard(index: 1);
      // Only the answer is left.
      expect(notifier.state.phase, AssistantPhase.answer);
      expect(repo.discardCalls, ['AST-1', 'AST-2']);
    });
  });

  group('spoken replies', () {
    test('a voice note speaks each say in order', () async {
      final speech = FakeSpeech();
      final notifier = _make(MultiRepo(), speech: speech);
      await notifier.debugSendVoice();
      await notifier.speechIdle;
      expect(speech.spoken, [
        'تمام، مهمة تكلم المورد. أأكدها؟',
        'And a note on order 16826.',
        'مبيعات النهاردة 12000',
      ]);
      expect(notifier.state.speakerOn, isTrue);
    });

    test('typed text stays silent unless the user turned the speaker on',
        () async {
      final speech = FakeSpeech();
      final notifier = _make(MultiRepo(), speech: speech);
      await notifier.sendText('x');
      await notifier.speechIdle;
      expect(speech.spoken, isEmpty);
      expect(notifier.state.speakerOn, isFalse);

      await notifier.setSpeaker(true);
      notifier.reset();
      await notifier.sendText('y');
      await notifier.speechIdle;
      expect(speech.spoken, hasLength(3));
    });

    test('toggle off silences even a voice note, and is remembered', () async {
      final speech = FakeSpeech();
      final store = FakeSpeakerStore();
      final notifier = _make(MultiRepo(), speech: speech, store: store);
      await notifier.setSpeaker(false);
      expect(store.value, isFalse);
      await notifier.debugSendVoice();
      await notifier.speechIdle;
      expect(speech.spoken, isEmpty);
    });

    test('a saved preference is loaded on start', () async {
      final speech = FakeSpeech();
      final store = FakeSpeakerStore(true);
      final notifier = _make(MultiRepo(), speech: speech, store: store);
      await notifier.sendText('typed');
      await notifier.speechIdle;
      expect(notifier.state.speakerPref, isTrue);
      expect(speech.spoken, isNotEmpty);
    });

    test('a new request, reset and turning the toggle off stop the speech',
        () async {
      final speech = FakeSpeech();
      final notifier = _make(MultiRepo(), speech: speech);
      await notifier.debugSendVoice();
      final afterFirst = speech.stops;
      notifier.stopSpeaking();
      expect(speech.stops, afterFirst + 1);
      notifier.reset();
      expect(speech.stops, afterFirst + 2);
      await notifier.setSpeaker(false);
      expect(speech.stops, afterFirst + 3);
    });
  });
}
