import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/core/router.dart' show routerProvider;
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/widgets/chat_floating_bubble.dart';
import 'package:jarz_pos/src/features/chat_inbox/state/chat_providers.dart';

void main() {
  late GoRouter router;

  GoRouter makeRouter() => GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (c, s) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => c.push('/chats/CHAT-1'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/chats/:name',
        builder: (c, s) => Consumer(
          builder: (c, ref, _) => Scaffold(
            body: TextButton(
              key: const ValueKey('min'),
              onPressed: () => chatMinimise(c, ref,
                  name: 'CHAT-1', label: 'Mona'),
              child: const Text('thread'),
            ),
          ),
        ),
      ),
    ]);

  Widget app({bool allowed = true}) {
    router = makeRouter();
    return ProviderScope(
      overrides: [
        canAccessChatsProvider.overrideWith((ref) => allowed),
        chatUnreadTotalProvider.overrideWith(
          (ref) async => const ChatUnreadTotal(unreadTotal: 3),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (c, child) =>
            ChatFloatingBubbleHost(router: router, child: child!),
      ),
    );
  }

  testWidgets('bubble shows after minimise, reopens, hides, closes',
      (tester) async {
    await tester.pumpWidget(app());
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('thread'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('min')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-bubble')), findsOneWidget);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-bubble')));
    await tester.pumpAndSettle();
    expect(find.text('thread'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('min')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-bubble')), findsOneWidget);

    await tester.longPress(find.byKey(const ValueKey('chat-bubble')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);
  });

  testWidgets('hidden for users without chat access', (tester) async {
    await tester.pumpWidget(app(allowed: false));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('min')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);
  });

  testWidgets('dragging snaps to the nearest side edge', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('min')));
    await tester.pumpAndSettle();
    final f = find.byKey(const ValueKey('chat-bubble'));
    await tester.drag(f, const Offset(-600, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(f).dx, 8);
  });

  // 19 Dec 2026: routerProvider builds a NEW GoRouter when the auth state
  // changes (login). The bubble kept the start-up router, so tapping it pushed
  // on a router nobody showed and the chat never reopened.
  testWidgets('reopens the chat after the app router is replaced (login)',
      (tester) async {
    final generation = StateProvider<int>((ref) => 0);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        canAccessChatsProvider.overrideWith((ref) => true),
        chatUnreadTotalProvider.overrideWith(
          (ref) async => const ChatUnreadTotal(unreadTotal: 0),
        ),
        routerProvider.overrideWith((ref) {
          ref.watch(generation);
          return makeRouter();
        }),
      ],
      child: Consumer(
        builder: (c, ref, _) => MaterialApp.router(
          routerConfig: ref.watch(routerProvider),
          builder: (c, child) => ChatFloatingBubbleHost(child: child!),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
    );
    container.read(generation.notifier).state++; // the login swap
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('min')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-bubble')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-bubble')));
    await tester.pumpAndSettle();
    expect(find.text('thread'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-bubble')), findsNothing);
  });
}
