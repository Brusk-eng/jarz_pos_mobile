import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

class _RetryRepo extends AssistantRepository {
  _RetryRepo({this.failures = 1}) : super(Dio());

  int failures;
  final confirmCalls = <({String request, Map<String, dynamic> draft})>[];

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
        'request': 'AST-2026-00042',
        'kind': 'purchase_request',
        'draft': {
          'pos_profile': 'Factory',
          'lines': [
            {'item_code': 'OIL', 'item_name': 'Oil', 'qty': 10, 'uom': 'Kg'},
          ],
        },
      });

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    confirmCalls.add((request: request, draft: draft.toJson()));
    if (failures > 0) {
      failures--;
      throw Exception('Item OIL is disabled');
    }
    return AssistantConfirmResult.fromJson({
      'ok': true,
      'request': request,
      'kind': draft.kind,
      'result_doctype': 'Material Request',
      'result_name': 'MR-1',
    });
  }
}

void main() {
  test('a failed confirm keeps the card editable and a retry sends the edit',
      () async {
    final repo = _RetryRepo();
    final notifier = AssistantNotifier(repo, loadOnCreate: false);
    addTearDown(notifier.dispose);

    await notifier.sendText('محتاجين ١٠ كيلو زيت');
    expect(notifier.state.phase, AssistantPhase.draft);
    expect(notifier.state.confirmFailed, isFalse);

    await notifier.confirm();
    expect(notifier.state.phase, AssistantPhase.draft);
    expect(notifier.state.confirmFailed, isTrue);
    expect(notifier.state.confirmError.toString(), contains('disabled'));
    expect(notifier.state.draft, isNotNull);

    // The user edits the quantity on the same card.
    final draft = notifier.state.draft! as PurchaseRequestDraft;
    notifier.updateDraft(draft.copyWith(
      lines: [draft.lines.single.copyWith(qty: 7)],
    ));
    expect(notifier.state.confirmFailed, isTrue);

    await notifier.confirm();
    expect(repo.confirmCalls.length, 2);
    expect(repo.confirmCalls.map((c) => c.request).toSet(), {'AST-2026-00042'});
    expect((repo.confirmCalls.first.draft['lines'] as List).single['qty'], 10);
    expect((repo.confirmCalls.last.draft['lines'] as List).single['qty'], 7);
    expect(notifier.state.phase, AssistantPhase.done);
    expect(notifier.state.confirmFailed, isFalse);
    expect(notifier.state.confirmResult?.resultName, 'MR-1');
  });

  test('a new request clears the old failure', () async {
    final repo = _RetryRepo(failures: 5);
    final notifier = AssistantNotifier(repo, loadOnCreate: false);
    addTearDown(notifier.dispose);
    await notifier.sendText('x');
    await notifier.confirm();
    expect(notifier.state.confirmFailed, isTrue);
    notifier.reset();
    expect(notifier.state.confirmFailed, isFalse);
  });
}
