import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/studio_api.dart';
import 'assistant_models.dart';

/// What the draft cards' pickers read from the Studio: pieces, shoots, the
/// shots of a shoot and the open tasks. People and flavours come from
/// `assistant.bootstrap`. Every list is the person's own view (the Studio
/// endpoints apply their role), so a picker never offers what they cannot see.
/// Tests override [assistantLookupsProvider].
class AssistantLookups {
  const AssistantLookups([this._api]);
  final StudioApi? _api;

  StudioApi get _a {
    final a = _api;
    if (a == null) throw StateError('No Studio API');
    return a;
  }

  Future<List<AssistantChoice>> pieces({String? q}) async {
    final page = await _a.piecesList(
      q: (q ?? '').trim().isEmpty ? null : q!.trim(),
      limit: 30,
    );
    return [
      for (final p in page.items)
        AssistantChoice(
          p.id,
          p.titleAr?.isNotEmpty == true && p.title.isEmpty
              ? p.titleAr!
              : p.title,
          p.stage.wire,
          p.currentVersion?.id,
          p.modified,
        ),
    ];
  }

  Future<List<AssistantChoice>> shoots() async {
    final page = await _a.shootsList(limit: 30);
    return [
      for (final s in page.items)
        AssistantChoice(
          s.id,
          s.title,
          [
            if (s.shootDate != null) s.shootDate!,
            if (s.place != null) s.place!,
          ].join(' · '),
        ),
    ];
  }

  Future<List<AssistantChoice>> shots(String shootId) async {
    final shoot = await _a.shootsGet(shootId: shootId);
    return [
      for (final s in shoot.shots)
        AssistantChoice(s.id, s.what, s.setup, shoot.title),
    ];
  }

  Future<List<AssistantChoice>> openTasks() async {
    final page = await _a.todayTasks(status: 'open', limit: 50);
    return [for (final t in page.items) AssistantChoice(t.id, t.text, t.due)];
  }
}

final assistantLookupsProvider = Provider<AssistantLookups>(
  (ref) => AssistantLookups(ref.watch(studioApiProvider)),
);
