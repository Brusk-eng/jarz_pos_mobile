// "Open order": the Kanban board is pointed at the tapped order.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_order_ref_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/widgets/chat_order_ref_sheet.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';

class _FakeBoard extends StateNotifier<KanbanState> implements KanbanNotifier {
  _FakeBoard(super.state);
  final searches = <String>[];
  final branchCalls = <Set<String>>[];

  @override
  void updateFilters(KanbanFilters f) {
    searches.add(f.searchTerm);
    state = state.copyWith(filters: f);
  }

  @override
  void setSelectedBranches(Set<String> b) {
    branchCalls.add(b);
    state = state.copyWith(selectedBranches: b);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

ProviderContainer _container(_FakeBoard board) => ProviderContainer(
      overrides: [kanbanProvider.overrideWith((ref) => board)],
    );

void main() {
  test('sets the search to the order number and adds a missing branch', () {
    final board = _FakeBoard(KanbanState(selectedBranches: {'Dokki'}));
    final c = _container(board);
    chatShowOrderOnBoard(
      c,
      const ChatResolvedOrder(
          found: true,
          salesInvoice: 'ACC-SINV-1',
          orderNumber: '24129',
          posProfile: 'Maadi'),
    );
    expect(board.searches, ['24129']);
    expect(board.branchCalls, [
      {'Dokki', 'Maadi'},
    ]);
  });

  test('falls back to the invoice name; branch untouched when already shown',
      () {
    final board = _FakeBoard(KanbanState(selectedBranches: {'Dokki'}));
    final c = _container(board);
    chatShowOrderOnBoard(
      c,
      const ChatResolvedOrder(
          found: true, salesInvoice: 'ACC-SINV-1', posProfile: 'Dokki'),
    );
    expect(board.searches, ['ACC-SINV-1']);
    expect(board.branchCalls, isEmpty);
  });
}
