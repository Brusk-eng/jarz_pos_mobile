import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/factory_order_holds.dart';
import 'replenishment_providers.dart';

/// Factory orders still waiting, read again with every plan refresh.
final factoryOrderHoldsProvider =
    AsyncNotifierProvider.autoDispose<
      FactoryOrderHoldsNotifier,
      List<FactoryHoldOrder>
    >(FactoryOrderHoldsNotifier.new);

class FactoryOrderHoldsNotifier
    extends AutoDisposeAsyncNotifier<List<FactoryHoldOrder>> {
  @override
  Future<List<FactoryHoldOrder>> build() {
    ref.watch(replenishmentDraftProvider.select((d) => d.generation));
    return ref.watch(factoryOrderHoldsServiceProvider).getOrders();
  }

  /// Saves the [edits] (jars kept, by [factoryHoldKey]), then reloads the plan
  /// once so the free jars change with them. A choice that saved leaves [edits];
  /// after an error the rest stay in it. Returns null on success.
  Future<Object?> save(Map<String, double> edits) async {
    final orders = state.valueOrNull ?? const <FactoryHoldOrder>[];
    final splits = splitFactoryHolds(orders, edits);
    final service = ref.read(factoryOrderHoldsServiceProvider);
    // Autodispose: closing the page mid-save must not drop the later posts.
    final link = ref.keepAlive();
    List<FactoryHoldOrder>? latest;
    Object? failure;
    try {
      for (final order in orders) {
        for (final line in order.lines) {
          final key = factoryHoldKey(order, line);
          if (!edits.containsKey(key)) continue;
          final split = splits[key]!;
          latest = await service.setKeep(
            invoice: order.invoice,
            itemCode: line.itemCode,
            keepQty: split.kept >= split.max ? null : split.kept,
          );
          edits.remove(key);
        }
      }
    } catch (error) {
      failure = error;
    } finally {
      link.close();
    }
    if (latest != null) {
      state = AsyncData(latest);
      ref.read(replenishmentDraftProvider.notifier).refreshPlan();
    }
    return failure;
  }
}
