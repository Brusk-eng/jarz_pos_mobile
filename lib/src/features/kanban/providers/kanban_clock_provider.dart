import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The board's wall clock, ticking once a minute.
///
/// Kanban cards turn yellow (due within two hours) and red (late) as time
/// passes, without any change to the order itself. Cards watch this so they
/// re-judge themselves every minute. Tests override it with a fixed time.
final kanbanClockProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream<DateTime>.periodic(
    const Duration(minutes: 1),
    (_) => DateTime.now(),
  );
});

/// The current board time: the last clock tick, or now before the first one.
DateTime kanbanNow(AsyncValue<DateTime> clock) => clock.valueOrNull ?? DateTime.now();
