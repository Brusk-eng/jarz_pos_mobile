import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Picks the Arabic or English text for the language the app shows now.
/// Strings live in the screens that use them (no .arb edit, see CONTRACT).
String tr(BuildContext context, String en, String ar) =>
    isArabic(context) ? ar : en;

bool isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

const _kLocaleKey = 'staff_locale';

/// Loaded in `main_staff.dart` before the app starts so the first frame is
/// already in the saved language. Default: Arabic.
final staffInitialLocaleProvider = Provider<Locale>((ref) => const Locale('ar'));

class StaffLocaleNotifier extends StateNotifier<Locale> {
  StaffLocaleNotifier(super.initial);

  Future<void> set(Locale locale) async {
    state = locale;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kLocaleKey, locale.languageCode);
    } catch (_) {}
  }
}

final staffLocaleProvider =
    StateNotifierProvider<StaffLocaleNotifier, Locale>(
      (ref) => StaffLocaleNotifier(ref.watch(staffInitialLocaleProvider)),
    );

Future<Locale> loadStaffLocale() async {
  try {
    final p = await SharedPreferences.getInstance();
    final code = p.getString(_kLocaleKey);
    if (code == 'en') return const Locale('en');
  } catch (_) {}
  return const Locale('ar');
}
