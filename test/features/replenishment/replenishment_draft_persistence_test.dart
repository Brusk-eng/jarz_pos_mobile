import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/replenishment/data/replenishment_draft_store.dart';
import 'package:jarz_pos/src/features/replenishment/state/replenishment_providers.dart';

class _MemoryStore implements ReplenishmentDraftStore {
  Map<String, Map<String, double>> saved = {};

  @override
  Future<Map<String, Map<String, double>>> load(DateTime now) async => {
    for (final e in saved.entries) e.key: Map<String, double>.from(e.value),
  };

  @override
  Future<void> save(Map<String, Map<String, double>> edits, DateTime now) async {
    saved = {
      for (final e in edits.entries)
        if (e.value.isNotEmpty) e.key: Map<String, double>.from(e.value),
    };
  }
}

void main() {
  final day = DateTime(2026, 12, 18, 10);

  group('decodeDraft', () {
    test('keeps today\'s draft', () {
      final raw = encodeDraft({
        'Dokki - J': {'Lotus Large': 5},
      }, day);
      expect(decodeDraft(raw, day.add(const Duration(hours: 8))), {
        'Dokki - J': {'Lotus Large': 5.0},
      });
    });

    test('drops a draft from another day', () {
      final raw = encodeDraft({
        'Dokki - J': {'Lotus Large': 5},
      }, day);
      expect(decodeDraft(raw, day.add(const Duration(days: 1))), isEmpty);
    });

    test('survives junk', () {
      expect(decodeDraft('not json', day), isEmpty);
      expect(decodeDraft(null, day), isEmpty);
    });
  });

  group('draft notifier', () {
    setUp(() => ReplenishmentDraftNotifier.now = () => day);

    test('typed figures come back after the screen is left', () async {
      final store = _MemoryStore();
      var container = ProviderContainer(
        overrides: [replenishmentDraftStoreProvider.overrideWithValue(store)],
      );
      final sub = container.listen(replenishmentDraftProvider, (_, _) {});
      container
          .read(replenishmentDraftProvider.notifier)
          .setQty('Dokki - J', 'Lotus Large', 7, recommended: 8);
      await Future<void>.delayed(Duration.zero);
      sub.close();
      container.dispose();

      container = ProviderContainer(
        overrides: [replenishmentDraftStoreProvider.overrideWithValue(store)],
      );
      container.listen(replenishmentDraftProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(replenishmentDraftProvider).edits['Dokki - J'],
        {'Lotus Large': 7.0},
      );
      container.dispose();
    });

    test('typing the recommendation back clears the change', () async {
      final store = _MemoryStore();
      final container = ProviderContainer(
        overrides: [replenishmentDraftStoreProvider.overrideWithValue(store)],
      );
      container.listen(replenishmentDraftProvider, (_, _) {});
      final n = container.read(replenishmentDraftProvider.notifier);
      n.setQty('Dokki - J', 'Lotus Large', 7, recommended: 8);
      n.setQty('Dokki - J', 'Lotus Large', 8, recommended: 8);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(replenishmentDraftProvider).edits, isEmpty);
      expect(store.saved, isEmpty);
      container.dispose();
    });

    test('reset clears one branch only', () async {
      final store = _MemoryStore();
      final container = ProviderContainer(
        overrides: [replenishmentDraftStoreProvider.overrideWithValue(store)],
      );
      container.listen(replenishmentDraftProvider, (_, _) {});
      final n = container.read(replenishmentDraftProvider.notifier);
      n.setQty('Dokki - J', 'Lotus Large', 7, recommended: 8);
      n.setQty('Nasr city - J', 'Lotus Large', 30, recommended: 26);
      final before = container.read(replenishmentDraftProvider).generation;
      n.resetBranch('Dokki - J');
      await Future<void>.delayed(Duration.zero);
      final draft = container.read(replenishmentDraftProvider);
      expect(draft.edits.keys, ['Nasr city - J']);
      expect(draft.generation, greaterThan(before));
      expect(store.saved.keys, ['Nasr city - J']);
      container.dispose();
    });
  });
}
