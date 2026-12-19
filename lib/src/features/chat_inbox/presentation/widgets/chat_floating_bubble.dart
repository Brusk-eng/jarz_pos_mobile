// The floating chat bubble: a conversation the moderator minimised stays one
// tap away on every screen of the app (order screen, kanban, ...).
//
// Wired in from `OrderAlertOverlay` (a non-core file that already wraps the
// routed child in `MaterialApp.builder`), so the bubble sits above every
// route. It is above the Navigator, so it opens the thread through the
// GoRouter, exactly as the inbox does.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/network/user_service.dart';
import '../../../../core/router.dart' show routerProvider;
import '../../state/chat_providers.dart';
import '../chat_labels.dart';

/// The conversation that is minimised to the bubble.
class ChatMinimised {
  const ChatMinimised({required this.name, required this.label});
  final String name;
  final String label;
}

/// `null` = no bubble. Kept in memory only.
final chatMinimisedProvider = StateProvider<ChatMinimised?>((ref) => null);

/// Minimise [name]: the bubble appears and the thread screen is closed.
void chatMinimise(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required String label,
}) {
  ref.read(chatMinimisedProvider.notifier).state =
      ChatMinimised(name: name, label: label);
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(AppRoutes.chats);
  }
}

class ChatFloatingBubbleHost extends ConsumerStatefulWidget {
  const ChatFloatingBubbleHost({super.key, required this.child, this.router});

  final Widget child;

  /// Tests pass their own router; the app uses [routerProvider].
  final GoRouter? router;

  @override
  ConsumerState<ChatFloatingBubbleHost> createState() =>
      _ChatFloatingBubbleHostState();
}

class _ChatFloatingBubbleHostState
    extends ConsumerState<ChatFloatingBubbleHost> {
  static const double _size = 56;
  static const double _margin = 8;

  GoRouter? _router;
  String _path = '';
  bool _onRight = true;
  double? _top; // null = default (bottom, above the bottom bar)
  Offset? _drag; // top-left while dragging
  bool _overTrash = false;

  /// Follows [routerProvider]: it builds a NEW GoRouter whenever the auth state
  /// changes (login, logout), so a router read once at start-up is the dead
  /// pre-login one and pushing on it opens nothing (bug of 19 Dec 2026).
  void _follow(GoRouter router) {
    if (identical(router, _router)) return;
    _router?.routerDelegate.removeListener(_onRoute);
    _router = router;
    _path = _currentPath(router);
    router.routerDelegate.addListener(_onRoute);
  }

  String _currentPath(GoRouter r) {
    try {
      final config = r.routerDelegate.currentConfiguration;
      // `last` is the pushed page for an imperative `push`; `uri` is not.
      final last = config.lastOrNull?.matchedLocation;
      return last == null || last.isEmpty ? config.uri.path : last;
    } catch (_) {
      return '';
    }
  }

  void _onRoute() {
    if (_router == null) return;
    final path = _currentPath(_router!);
    if (path == _path || !mounted) return;
    final phase = WidgetsBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      // Notified while the router itself is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _path = _currentPath(_router!));
      });
    } else {
      setState(() => _path = path);
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _follow(widget.router ?? ref.watch(routerProvider));
    final minimised = ref.watch(chatMinimisedProvider);
    final allowed = ref.watch(canAccessChatsProvider);
    final open = minimised != null &&
        _path == AppRoutes.chatThreadFor(minimised.name);
    final show = minimised != null && allowed && !open;
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (show) Positioned.fill(child: _layer(context, minimised)),
      ],
    );
  }

  Widget _layer(BuildContext context, ChatMinimised minimised) {
    final media = MediaQuery.of(context);
    final w = media.size.width;
    final h = media.size.height;
    final minTop = media.padding.top + _margin;
    final maxTop = h - media.padding.bottom - _size - _margin;
    final restTop = (_top ?? (h - media.padding.bottom - 170)).clamp(
      minTop,
      maxTop < minTop ? minTop : maxTop,
    );
    final restLeft = _onRight ? w - _size - _margin : _margin;
    final pos = _drag ?? Offset(restLeft, restTop);
    final unread =
        ref.watch(chatUnreadTotalProvider).valueOrNull?.unreadTotal ?? 0;

    return Stack(
      children: [
        if (_drag != null)
          Positioned(
            bottom: media.padding.bottom + 24,
            left: w / 2 - 30,
            child: AnimatedScale(
              scale: _overTrash ? 1.25 : 1,
              duration: const Duration(milliseconds: 120),
              child: Container(
                key: const ValueKey('chat-bubble-close-target'),
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _overTrash ? Colors.red : Colors.black54,
                ),
                child: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ),
        AnimatedPositioned(
          duration: Duration(milliseconds: _drag == null ? 180 : 0),
          curve: Curves.easeOut,
          left: pos.dx,
          top: pos.dy,
          child: GestureDetector(
            key: const ValueKey('chat-bubble'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _router?.push(AppRoutes.chatThreadFor(minimised.name)),
            onLongPress: _close,
            onPanStart: (_) => setState(() => _drag = Offset(restLeft, restTop)),
            onPanUpdate: (d) {
              final next = (_drag ?? pos) + d.delta;
              final cx = next.dx + _size / 2;
              final cy = next.dy + _size / 2;
              final trash = (cx - w / 2).abs() < 50 &&
                  cy > h - media.padding.bottom - 110;
              setState(() {
                _drag = next;
                _overTrash = trash;
              });
            },
            onPanEnd: (_) {
              final d = _drag;
              if (d == null) return;
              if (_overTrash) {
                _overTrash = false;
                _drag = null;
                _close();
                return;
              }
              setState(() {
                _onRight = d.dx + _size / 2 > w / 2;
                _top = d.dy;
                _drag = null;
                _overTrash = false;
              });
            },
            child: _bubble(context, minimised.label, unread),
          ),
        ),
      ],
    );
  }

  void _close() {
    ref.read(chatMinimisedProvider.notifier).state = null;
    if (mounted) setState(() => _drag = null);
  }

  Widget _bubble(BuildContext context, String label, int unread) {
    final scheme = Theme.of(context).colorScheme;
    final trimmed = label.trim();
    final initial =
        trimmed.isEmpty ? '' : String.fromCharCode(trimmed.runes.first);
    // No Tooltip: this sits above the Navigator, so there is no Overlay.
    return Semantics(
      button: true,
      label: chatBi(context, 'Open chat', 'افتح المحادثة'),
      child: SizedBox(
        width: _size,
        height: _size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              elevation: 6,
              shape: const CircleBorder(),
              color: scheme.primary,
              child: SizedBox(
                width: _size,
                height: _size,
                child: Center(
                  child: initial.isEmpty
                      ? Icon(Icons.chat, color: scheme.onPrimary)
                      : Text(
                          initial.toUpperCase(),
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ),
            if (unread > 0)
              Positioned(
                top: -4,
                right: -4,
                child: Container(
                  key: const ValueKey('chat-bubble-badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    unread > 99 ? '99+' : '$unread',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
