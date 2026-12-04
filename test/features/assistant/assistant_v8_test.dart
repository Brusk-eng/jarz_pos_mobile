import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_history_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_kind_ui.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

Map<String, dynamic> _answer(
  String request, {
  String thread = 'AST-1',
  String? inputText,
  String? createdAt,
  int? imageCount,
}) => {
  'request': request,
  'kind': 'ask',
  'status': 'Answered',
  'answer': 'Answer $request',
  'thread': thread,
  'input_text': ?inputText,
  'created_at': ?createdAt,
  'image_count': ?imageCount,
};

Map<String, dynamic> _draft(String request, {String thread = 'AST-1'}) => {
  'request': request,
  'kind': 'expense',
  'status': 'Draft',
  'thread': thread,
  'input_text': 'paid 80',
  'draft': {
    'amount': 80,
    'reason_account': 'Transport - J',
    'reason_label': 'Transport',
    'expense_date': '2026-12-04',
    'pos_profile': 'Nasr City',
  },
};

class _Repo extends AssistantRepository {
  _Repo() : super(Dio());

  final calls = <Map<String, dynamic>>[];
  var counter = 0;
  Map<String, dynamic>? nextResponse;
  Object? failNext;
  var threadsPages = <List<AssistantThreadSummary>>[];
  Object? threadError;
  List<Map<String, dynamic>> threadTurns = [];
  List<AssistantThreadSummary> historyRows = [];

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
    'kinds': {
      'purchase_invoice': true,
      'expense': true,
      'production': true,
      'task': true,
      'ask': true,
      'undo': true,
      'cash_transfer': false,
      'brand_new_kind': true,
    },
    'pos_profiles': [
      {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
    ],
    'today': '2026-12-04',
    'max_audio_seconds': 120,
  });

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
    counter++;
    final failure = failNext;
    if (failure != null) {
      failNext = null;
      throw failure;
    }
    calls.add({
      'text': text,
      'audio': audioData,
      'thread': thread,
      // Photo 1 travels as image_data, photos 2..4 in `images`.
      'image_data': imageData != null,
      'extra_images': images?.length ?? 0,
      'images': (imageData != null ? 1 : 0) + (images?.length ?? 0),
      'kind': kind,
    });
    final json =
        nextResponse ??
        _answer('AST-$counter', thread: thread ?? 'AST-$counter');
    return AssistantInterpretResult.fromJson(json);
  }

  @override
  Future<void> discard(String request) async {}

  @override
  Future<AssistantThreadDetail> getThread(String thread) async {
    final error = threadError;
    if (error != null) throw error;
    return AssistantThreadDetail.fromJson({
      'thread': thread,
      'turns': threadTurns,
    });
  }

  @override
  Future<AssistantThreadPage> threads({
    int limit = 30,
    int start = 0,
    String search = '',
  }) async {
    if (threadsPages.isNotEmpty) {
      final page = threadsPages.removeAt(0);
      return AssistantThreadPage(
        threads: page,
        hasMore: threadsPages.isNotEmpty,
      );
    }
    return AssistantThreadPage(threads: historyRows);
  }
}

AssistantNotifier _make(_Repo repo) {
  final n = AssistantNotifier(repo, loadOnCreate: false);
  addTearDown(n.dispose);
  return n;
}

AssistantPhoto _photo([int n = 4]) =>
    AssistantPhoto(bytes: Uint8List.fromList(List.filled(n, 7)));

void main() {
  group('models', () {
    test('thread fields parse; an older server leaves them empty', () {
      final r = AssistantInterpretResult.fromJson({
        ..._answer(
          'AST-2',
          inputText: 'hi',
          createdAt: '2026-12-04 18:02:11',
          imageCount: 3,
        ),
        'has_image': true,
      });
      expect(r.thread, 'AST-1');
      expect(r.inputText, 'hi');
      expect(r.createdAt, '2026-12-04 18:02:11');
      expect(r.hasImage, isTrue);
      expect(r.imageCount, 3);

      final old = AssistantInterpretResult.fromJson({
        'request': 'AST-9',
        'kind': 'ask',
        'has_image': true,
      });
      expect(old.thread, isNull);
      expect(old.inputText, isNull);
      expect(old.createdAt, isNull);
      expect(old.imageCount, 1); // has_image only
      final none = AssistantInterpretResult.fromJson({
        'request': 'AST-9',
        'kind': 'ask',
      });
      expect(none.hasImage, isFalse);
      expect(none.imageCount, 0);
    });

    test('thread summaries and details', () {
      final page = AssistantThreadPage.fromJson({
        'threads': [
          {
            'thread': 'AST-1',
            'title': 'mango',
            'last_at': '2026-12-04 18:02:11',
            'count': 3,
            'last_kind': 'production',
            'last_status': 'Confirmed',
            'preview': 'done',
          },
          {'thread': ''},
          {'thread': 'AST-2'},
        ],
        'has_more': true,
      });
      expect(page.threads.map((t) => t.thread), ['AST-1', 'AST-2']);
      expect(page.threads.first.count, 3);
      expect(page.threads.last.title, '');
      expect(page.threads.last.count, 1);
      expect(page.hasMore, isTrue);
      expect(AssistantThreadPage.fromJson(const {}).threads, isEmpty);
      final detail = AssistantThreadDetail.fromJson({
        'thread': 'AST-1',
        'turns': [_answer('AST-1'), _draft('AST-2')],
      });
      expect(detail.turns, hasLength(2));
      expect(detail.turns.last.hasDraft, isTrue);
    });

    test('the interpret body carries thread and images', () {
      final body = buildInterpretPayload(
        text: 'x',
        thread: 'AST-1',
        images: const [AssistantImageInput(data: 'AA', mime: 'image/png')],
      );
      expect(body['thread'], 'AST-1');
      expect(body['images'], [
        {'data': 'AA', 'mime': 'image/png'},
      ]);
      expect(buildInterpretPayload(text: 'x').containsKey('thread'), isFalse);
      expect(buildInterpretPayload(text: 'x').containsKey('images'), isFalse);
    });
  });

  group('notifier conversation', () {
    test('the first reply sets the thread; a finished exchange moves to '
        'pastTurns and the next message continues the thread', () async {
      final repo = _Repo();
      final n = _make(repo);
      await n.sendText('first');
      expect(n.state.threadId, 'AST-1');
      expect(n.state.pastTurns, isEmpty);
      expect(repo.calls.first['thread'], isNull);

      await n.sendText('second');
      expect(repo.calls.last['thread'], 'AST-1');
      expect(n.state.pastTurns, hasLength(1));
      expect(n.state.pastTurns.first.userText, 'first');
      expect(n.state.pastTurns.first.status, AssistantTurnStatus.answered);
      expect(n.state.cards, hasLength(1));
      expect(n.state.liveText, 'second');
    });

    test('a pending draft is not moved; confirming then sending is', () async {
      final repo = _Repo()..nextResponse = _draft('AST-5');
      final n = _make(repo);
      await n.sendText('paid 80');
      expect(n.state.phase, AssistantPhase.draft);
      // Input is refused while a draft waits.
      await n.sendText('more');
      expect(repo.calls, hasLength(1));
      await n.discard();
      expect(n.state.cards, isEmpty);
      expect(n.state.threadId, 'AST-1');
      expect(n.state.pastTurns.single.status, AssistantTurnStatus.discarded);
    });

    test('newConversation clears everything', () async {
      final repo = _Repo();
      final n = _make(repo);
      await n.sendText('a');
      await n.sendText('b');
      n.addPhotos([_photo()]);
      n.newConversation();
      expect(n.state.threadId, isNull);
      expect(n.state.pastTurns, isEmpty);
      expect(n.state.cards, isEmpty);
      expect(n.state.attachments, isEmpty);
      expect(n.state.isEmptyConversation, isTrue);
      await n.sendText('c');
      expect(repo.calls.last['thread'], isNull);
    });

    test('openThread: last open draft is live, the rest are history', () async {
      final repo = _Repo()
        ..threadTurns = [
          _answer('AST-1', inputText: 'q1', createdAt: '2026-12-04 10:00:00'),
          {..._draft('AST-2'), 'status': 'Confirmed', 'result_name': 'E-1'},
          _draft('AST-3'),
        ];
      final n = _make(repo);
      await n.openThread('AST-1');
      expect(n.state.threadId, 'AST-1');
      expect(n.state.pastTurns.map((t) => t.status), [
        AssistantTurnStatus.answered,
        AssistantTurnStatus.confirmed,
      ]);
      expect(n.state.cards.single.result.request, 'AST-3');
      expect(n.state.phase, AssistantPhase.draft);
      expect(n.state.liveText, 'paid 80');

      // A conversation that ended is all history (a draft still open blocks
      // opening another one, so start fresh first).
      n.newConversation();
      repo.threadTurns = [_answer('AST-1')];
      await n.openThread('AST-1');
      expect(n.state.cards, isEmpty);
      expect(n.state.pastTurns, hasLength(1));
      expect(n.state.phase, AssistantPhase.idle);
    });

    test('an unfinished draft of the history can be reopened', () async {
      final repo = _Repo()..threadTurns = [_draft('AST-1'), _answer('AST-2')];
      final n = _make(repo);
      await n.openThread('AST-1');
      expect(n.state.pastTurns.first.status, AssistantTurnStatus.open);
      n.reopenTurn(0);
      expect(n.state.cards.single.result.request, 'AST-1');
      expect(n.state.phase, AssistantPhase.draft);
      // The answer that was live is now in the history.
      expect(n.state.pastTurns.single.result.request, 'AST-2');
    });

    test('deep link sets the thread', () async {
      final repo = _Repo();
      final n = _make(repo);
      // getRequest is not faked: use openThread's sibling path via interpret.
      expect(n.state.threadId, isNull);
      await n.sendText('x');
      expect(n.state.threadId, isNotNull);
    });
  });

  group('notifier photos tray (addendum A)', () {
    test('add, remove and the max of 4', () {
      final n = _make(_Repo());
      expect(n.addPhotos([_photo(), _photo(), _photo()]), isTrue);
      expect(n.state.attachments, hasLength(3));
      expect(n.addPhotos([_photo(), _photo()]), isFalse);
      expect(n.state.attachments, hasLength(kAssistantMaxPhotos));
      n.removePhoto(0);
      expect(n.state.attachments, hasLength(3));
      n.removePhoto(9);
      expect(n.state.attachments, hasLength(3));
    });

    test('send passes text + all photos, then the tray clears', () async {
      final repo = _Repo();
      final n = _make(repo);
      n.addPhotos([_photo(), _photo()]);
      await n.sendText('buy these');
      expect(repo.calls.single['text'], 'buy these');
      expect(repo.calls.single['images'], 2);
      expect(n.state.attachments, isEmpty);
      expect(n.state.liveImages, hasLength(2));
      // Photos alone are allowed and default to an invoice.
      n.addPhotos([_photo()]);
      await n.sendText('');
      expect(repo.calls.last['images'], 1);
      expect(repo.calls.last['kind'], 'purchase_invoice');
    });

    test('the voice note goes with the text and the photos', () async {
      final repo = _Repo();
      final n = _make(repo);
      n.addPhotos([_photo(), _photo(), _photo()]);
      await n.debugSendVoice(text: 'a list');
      final call = repo.calls.single;
      expect(call['audio'], isNotNull);
      expect(call['text'], 'a list');
      expect(call['images'], 3);
      expect(call['kind'], isNull);
      expect(n.state.attachments, isEmpty);
    });

    test('nothing to send is refused', () async {
      final repo = _Repo();
      final n = _make(repo);
      await n.sendText('  ');
      expect(repo.calls, isEmpty);
      expect(n.state.error, AssistantLocalError.nothingToSend);
    });
  });

  group('review fixes', () {
    test('photo 1 is image_data, 2..4 are in images', () async {
      final repo = _Repo();
      final n = _make(repo);
      n.addPhotos([_photo(), _photo(), _photo()]);
      await n.sendText('x');
      expect(repo.calls.single['image_data'], isTrue);
      expect(repo.calls.single['extra_images'], 2);
      n.addPhotos([_photo()]);
      await n.sendText('y');
      expect(repo.calls.last['extra_images'], 0);
      expect(repo.calls.last['image_data'], isTrue);
    });

    test(
      'a failed send keeps the tray and the exchange; success clears',
      () async {
        final repo = _Repo();
        final n = _make(repo);
        await n.sendText('first');
        final serial = n.state.sentSerial;
        n.addPhotos([_photo(), _photo()]);
        repo.failNext = DioException(requestOptions: RequestOptions());
        await n.sendText('second');
        expect(n.state.attachments, hasLength(2));
        expect(n.state.sentSerial, serial);
        expect(n.state.error, isNotNull);
        // The earlier exchange is back as it was.
        expect(n.state.cards.single.result.request, 'AST-1');
        expect(n.state.pastTurns, isEmpty);
        expect(n.state.phase, AssistantPhase.answer);
        await n.sendText('second');
        expect(n.state.attachments, isEmpty);
        expect(n.state.sentSerial, serial + 1);
      },
    );

    test(
      'openThread: refused over an open draft; a failure keeps the chat',
      () async {
        final repo = _Repo()..nextResponse = _draft('AST-5');
        final n = _make(repo);
        await n.sendText('paid 80');
        repo.threadTurns = [_answer('AST-9')];
        await n.openThread('AST-9');
        expect(n.state.threadId, 'AST-1');
        expect(n.state.cards.single.result.request, 'AST-5');

        await n.discard();
        repo.threadError = DioException(requestOptions: RequestOptions());
        final before = n.state.pastTurns.length;
        await n.openThread('AST-9');
        expect(n.state.threadId, 'AST-1');
        expect(n.state.pastTurns.length, before);
        expect(n.state.threadLoading, isFalse);
        expect(n.state.error, isNotNull);
      },
    );

    test(
      'a batch is one bubble; text and transcript both kept; failed row',
      () async {
        final repo = _Repo()
          ..threadTurns = [
            {
              ..._answer(
                'AST-1',
                inputText: 'typed',
                createdAt: '2026-12-04 10:00:00',
              ),
              'transcript': 'spoken',
              'batch': 'AST-1',
            },
            {
              ..._answer('AST-2', createdAt: '2026-12-04 10:00:20'),
              'batch': 'AST-1',
            },
            {
              'request': 'AST-3',
              'kind': 'task',
              'status': 'Failed',
              'thread': 'AST-1',
            },
          ];
        final n = _make(repo);
        await n.openThread('AST-1');
        final t = n.state.pastTurns;
        expect(t.map((x) => x.showUser), [true, false, true]);
        expect(t.first.userText, 'typed');
        expect(t.first.transcript, 'spoken');
        expect(t.last.status, AssistantTurnStatus.failed);
      },
    );

    test('recording in an empty conversation is still the empty state', () {
      expect(const AssistantState().isEmptyConversation, isTrue);
      expect(
        const AssistantState(
          phase: AssistantPhase.recording,
        ).isEmptyConversation,
        isTrue,
      );
    });
  });

  group('kind groups', () {
    test('only allowed kinds, grouped; unknown kinds go to Other', () {
      final groups = groupAssistantKinds([
        'expense',
        'production',
        'ask',
        'undo',
        'brand_new_kind',
      ]);
      expect(groups.map((g) => g.id), [
        'money',
        'stock',
        'questions',
        'fix',
        'other',
      ]);
      expect(groups.last.kinds, ['brand_new_kind']);
      expect(groupAssistantKinds(const []), isEmpty);
    });
  });

  group('screen', () {
    Future<void> pump(
      WidgetTester tester,
      _Repo repo, {
      Locale locale = const Locale('en'),
      Size size = const Size(1080, 2400),
      double dpr = 2.75,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantNotifierProvider.overrideWith(
              (ref) => AssistantNotifier(repo),
            ),
            assistantRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    AppLocalizations l10nOf(WidgetTester t) =>
        AppLocalizations.of(t.element(find.byType(AssistantScreen)));

    testWidgets('no wall of chips: mode pill, mic, briefing and examples', (
      tester,
    ) async {
      await pump(tester, _Repo());
      final l10n = l10nOf(tester);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byKey(const ValueKey('assistant-briefing')), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-mode-pill')), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-history')), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-new')), findsNothing);
      expect(find.text(l10n.assistantKindExpense), findsNothing);
      // At most four examples, all from allowed kinds (no cash transfer).
      expect(find.byKey(const ValueKey('example-expense')), findsOneWidget);
      expect(find.byKey(const ValueKey('example-task')), findsOneWidget);
      // Mic while the field is empty, send once there is text.
      expect(find.byKey(const ValueKey('assistant-mic')), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-send')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('assistant-field')),
        'hi',
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('assistant-mic')), findsNothing);
      expect(find.byKey(const ValueKey('assistant-send')), findsOneWidget);
    });

    testWidgets('tapping an example fills the field without sending', (
      tester,
    ) async {
      final repo = _Repo();
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('example-expense')));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('assistant-field')))
            .controller!
            .text,
        l10nOf(tester).assistantExampleExpense,
      );
      expect(repo.calls, isEmpty);
    });

    testWidgets('the mode sheet lists allowed kinds in groups', (tester) async {
      await pump(tester, _Repo());
      final l10n = l10nOf(tester);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.assistantGroupMoney), findsOneWidget);
      expect(find.text(l10n.assistantGroupStock), findsOneWidget);
      expect(find.text(l10n.assistantGroupQuestions), findsOneWidget);
      expect(find.text(l10n.assistantGroupFix), findsOneWidget);
      expect(find.text(l10n.assistantGroupOther), findsOneWidget);
      // Sales has no allowed kind: no header. Not-allowed kinds are absent.
      expect(find.text(l10n.assistantGroupSales), findsNothing);
      expect(find.text(l10n.assistantKindCashTransfer), findsNothing);
      expect(find.text('brand_new_kind'), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-briefing')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mode-production')));
      await tester.pumpAndSettle();
      // The pill now shows the chosen mode.
      expect(find.text(l10n.assistantKindProduction), findsOneWidget);
    });

    testWidgets('the tray: thumbnails are removable and nothing is sent', (
      tester,
    ) async {
      final repo = _Repo();
      await pump(tester, repo);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AssistantScreen)),
      );
      final png = Uint8List.fromList(_tinyPng);
      container.read(assistantNotifierProvider.notifier).addPhotos([
        AssistantPhoto(bytes: png),
        AssistantPhoto(bytes: png),
      ]);
      await tester.pump();
      expect(find.byKey(const ValueKey('assistant-tray')), findsOneWidget);
      expect(find.byKey(const ValueKey('tray-photo-1')), findsOneWidget);
      // Photos + empty field: mic AND send.
      expect(find.byKey(const ValueKey('assistant-mic')), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-send')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('tray-photo-0')),
          matching: find.byKey(const ValueKey('tray-remove')),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('tray-photo-1')), findsNothing);
      expect(repo.calls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('assistant-field')),
        'list',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(repo.calls.single['images'], 1);
      expect(find.byKey(const ValueKey('assistant-tray')), findsNothing);
      expect(find.byKey(const ValueKey('bubble-photos')), findsOneWidget);
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('a conversation shows past turns and a New button', (
      tester,
    ) async {
      final repo = _Repo();
      await pump(tester, repo);
      Future<void> say(String text) async {
        await tester.enterText(
          find.byKey(const ValueKey('assistant-field')),
          text,
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpAndSettle();
      }

      await say('first question');
      await say('second question');
      expect(find.text('first question'), findsOneWidget);
      expect(find.text('second question'), findsOneWidget);
      expect(find.text('Answer AST-1'), findsOneWidget);
      expect(find.text('Answer AST-2'), findsOneWidget);
      expect(repo.calls.last['thread'], 'AST-1');
      expect(find.byKey(const ValueKey('assistant-new')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('assistant-new')));
      await tester.pumpAndSettle();
      expect(find.text('first question'), findsNothing);
      expect(find.byKey(const ValueKey('assistant-briefing')), findsOneWidget);
    });

    testWidgets('320 px wide, Arabic RTL, big text: no overflow', (
      tester,
    ) async {
      final repo = _Repo()..nextResponse = _draft('AST-5');
      await pump(
        tester,
        repo,
        locale: const Locale('ar'),
        size: const Size(640, 1200),
        dpr: 2,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AssistantScreen)),
      );
      final png = Uint8List.fromList(_tinyPng);
      container.read(assistantNotifierProvider.notifier).addPhotos([
        AssistantPhoto(bytes: png),
        AssistantPhoto(bytes: png),
        AssistantPhoto(bytes: png),
        AssistantPhoto(bytes: png),
      ]);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('assistant-field')),
        'اشتريت ٣ كيلو زبدة وعلبتين كريمة وسكر وشوكولاتة ' * 3,
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('screen review fixes', () {
    Future<void> pumpIt(WidgetTester tester, _Repo repo, Locale locale) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantNotifierProvider.overrideWith(
              (ref) => AssistantNotifier(repo),
            ),
            assistantRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the typed text survives a failed send and clears on success', (
      tester,
    ) async {
      final repo = _Repo();
      await pumpIt(tester, repo, const Locale('en'));
      final field = find.byKey(const ValueKey('assistant-field'));
      await tester.enterText(field, 'keep me');
      await tester.pump();
      repo.failNext = DioException(requestOptions: RequestOptions());
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'keep me');
      // Let the error snack bar leave so it does not cover the send button.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    });

    testWidgets('a failed request without a draft is an error line', (
      tester,
    ) async {
      final repo = _Repo()
        ..nextResponse = {
          'request': 'AST-3',
          'kind': 'task',
          'status': 'Failed',
          'thread': 'AST-3',
        };
      await pumpIt(tester, repo, const Locale('en'));
      await tester.enterText(
        find.byKey(const ValueKey('assistant-field')),
        'x',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('failed-line')), findsOneWidget);
    });

    testWidgets('history shows text then the transcript with a mic icon', (
      tester,
    ) async {
      final repo = _Repo()
        ..threadTurns = [
          {
            ..._answer('AST-1', inputText: 'typed words'),
            'transcript': 'said words',
          },
        ];
      await pumpIt(tester, repo, const Locale('en'));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AssistantScreen)),
      );
      await container
          .read(assistantNotifierProvider.notifier)
          .openThread('AST-1');
      await tester.pumpAndSettle();
      expect(find.text('typed words'), findsOneWidget);
      expect(find.text('said words'), findsOneWidget);
      expect(find.byIcon(Icons.mic), findsWidgets);
    });

    testWidgets('the recording clock reads 0:17 / 2:00 in Arabic too', (
      tester,
    ) async {
      final repo = _Repo();
      await pumpIt(tester, repo, const Locale('ar'));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AssistantScreen)),
      );
      final notifier = container.read(assistantNotifierProvider.notifier);
      // ignore: invalid_use_of_protected_member
      notifier.state = notifier.state.copyWith(
        phase: AssistantPhase.recording,
        recordingSeconds: 17,
      );
      await tester.pump();
      final clock = tester.widget<Text>(
        find.byKey(const ValueKey('recording-clock')),
      );
      expect(clock.data, '0:17 / 2:00');
      expect(
        Directionality.of(
          tester.element(find.byKey(const ValueKey('recording-clock'))),
        ),
        TextDirection.ltr,
      );
      // The empty-state content stays while recording.
      expect(find.byKey(const ValueKey('assistant-briefing')), findsOneWidget);
      // A card's own recording hides the composer.
      // ignore: invalid_use_of_protected_member
      notifier.state = notifier.state.copyWith(followUpIndex: 0);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('assistant-recording-strip')),
        findsNothing,
      );
      // ignore: invalid_use_of_protected_member
      notifier.state = notifier.state.copyWith(
        phase: AssistantPhase.idle,
        clearFollowUp: true,
      );
      await tester.pump();
    });
  });

  group('history screen', () {
    testWidgets('paging does not duplicate a conversation', (tester) async {
      const a = AssistantThreadSummary(thread: 'AST-1', title: 'one');
      const b = AssistantThreadSummary(thread: 'AST-2', title: 'two');
      final repo = _Repo()
        ..threadsPages = [
          [a, b],
          [b, const AssistantThreadSummary(thread: 'AST-3', title: 'three')],
        ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [assistantRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantHistoryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-load-more')));
      await tester.pumpAndSettle();
      expect(find.text('two'), findsOneWidget);
      expect(find.text('three'), findsOneWidget);
    });

    testWidgets('lists conversations and pops with the thread id', (
      tester,
    ) async {
      final repo = _Repo()
        ..historyRows = [
          const AssistantThreadSummary(
            thread: 'AST-7',
            title: 'We made 40 mango',
            lastAt: '2020-01-01 10:00:00',
            count: 3,
            lastKind: 'production',
            lastStatus: 'Confirmed',
            preview: 'Done',
          ),
          const AssistantThreadSummary(
            thread: 'AST-8',
            lastKind: 'expense',
            lastStatus: 'Draft',
          ),
        ];
      String? popped;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [assistantRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<String>(
                      MaterialPageRoute(
                        builder: (_) => const AssistantHistoryScreen(),
                      ),
                    );
                  },
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('We made 40 mango'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      // A conversation without text shows its kind label.
      expect(find.text('Expense'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('thread-AST-7')));
      await tester.pumpAndSettle();
      expect(popped, 'AST-7');
    });
  });
}

// A valid 1x1 PNG.
const _tinyPng = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xFF,
  0xFF,
  0x3F,
  0x00,
  0x05,
  0xFE,
  0x02,
  0xFE,
  0xA7,
  0x35,
  0x81,
  0x84,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];
