import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the hand-typed Send to Branches quantities on the phone.
///
/// The factory complained (2026-12-18) that numbers they set by hand were gone
/// after they opened another page and came back: the draft lived only in an
/// auto-disposed provider. It is now written here on every change and read
/// back when the screen opens.
///
/// A draft belongs to one day. Tomorrow's plan is a different van, so a draft
/// saved on an earlier day is dropped instead of being applied to new figures.
abstract class ReplenishmentDraftStore {
  Future<Map<String, Map<String, double>>> load(DateTime now);
  Future<void> save(Map<String, Map<String, double>> edits, DateTime now);
}

String draftDayKey(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}';

/// Parses a stored draft, or returns an empty one when it is from another day
/// or unreadable. Pure, so the expiry rule is testable without a phone.
Map<String, Map<String, double>> decodeDraft(String? raw, DateTime now) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final data = jsonDecode(raw);
    if (data is! Map || data['day'] != draftDayKey(now)) return {};
    final edits = data['edits'];
    if (edits is! Map) return {};
    final out = <String, Map<String, double>>{};
    edits.forEach((warehouse, items) {
      if (warehouse is! String || items is! Map) return;
      final row = <String, double>{};
      items.forEach((code, qty) {
        if (code is String && qty is num) row[code] = qty.toDouble();
      });
      if (row.isNotEmpty) out[warehouse] = row;
    });
    return out;
  } catch (_) {
    return {};
  }
}

String encodeDraft(Map<String, Map<String, double>> edits, DateTime now) =>
    jsonEncode({
      'day': draftDayKey(now),
      'edits': {
        for (final e in edits.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      },
    });

class PrefsReplenishmentDraftStore implements ReplenishmentDraftStore {
  static const key = 'replenishment.draft.v1';

  @override
  Future<Map<String, Map<String, double>>> load(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    return decodeDraft(prefs.getString(key), now);
  }

  @override
  Future<void> save(
    Map<String, Map<String, double>> edits,
    DateTime now,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (edits.values.every((row) => row.isEmpty)) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, encodeDraft(edits, now));
  }
}

final replenishmentDraftStoreProvider = Provider<ReplenishmentDraftStore>(
  (ref) => PrefsReplenishmentDraftStore(),
);
