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

  /// Saves one choice, then reloads the plan so the free jars change with it.
  /// Returns null on success, the raw error otherwise.
  Future<Object?> setKeep(
    FactoryHoldOrder order,
    FactoryHoldLine line,
    bool keep,
  ) async {
    try {
      final orders = await ref
          .read(factoryOrderHoldsServiceProvider)
          .setKeep(
            invoice: order.invoice,
            itemCode: line.itemCode,
            keep: keep,
          );
      state = AsyncData(orders);
      ref.read(replenishmentDraftProvider.notifier).refreshPlan();
      return null;
    } catch (error) {
      return error;
    }
  }
}
