import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// Jarz brand colours for the POS app (same values as the Studio's brand
/// tokens, `studio_tokens.dart`).
class PosBrand {
  PosBrand._();

  /// Primary: buttons, selection, app-bar text. White on it is 10.4:1.
  static const plum = Color(0xFF434057);

  /// Brand berry, for soft highlights only (too light for text: 2.9:1).
  static const berry = Color(0xFFEF6B7A);

  /// Berry deep enough to carry white text / sit as text on white (5.0:1).
  static const berryDeep = Color(0xFFB8455A);

  static const blush = Color(0xFFF7E3EE);
  static const gold = Color(0xFF8A6D2F);

  /// Page background: a faint cool grey so white cards lift off it without
  /// heavy shadows.
  static const canvas = Color(0xFFF6F5F9);
  static const line = Color(0xFFE6E3EC);
}

/// The POS app theme.
///
/// Deliberately a theme-only refresh: colours, shapes, motion. It changes no
/// font family, no text sizes in body content and no input-field geometry, so
/// no layout can grow and overflow. Everything here is GPU-cheap: flat
/// surfaces with 1px outlines instead of blurred shadows, and fade-forward
/// page transitions instead of anything blurred or scaled per frame.
///
/// [actionIconTheme] is passed through from app.dart (the drawer button's
/// pending-approvals badge). [fontFamily] / [fontFamilyFallback] exist for the
/// screenshot tests, which must load fonts by hand; the app leaves them unset
/// and keeps the platform font.
ThemeData buildPosTheme({
  ActionIconThemeData? actionIconTheme,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: PosBrand.plum,
    brightness: Brightness.light,
  ).copyWith(
    primary: PosBrand.plum,
    onPrimary: Colors.white,
    secondary: PosBrand.berryDeep,
    onSecondary: Colors.white,
    secondaryContainer: PosBrand.blush,
    onSecondaryContainer: const Color(0xFF4A1F2B),
    tertiary: PosBrand.gold,
    surface: Colors.white,
    surfaceTint: Colors.transparent,
    outlineVariant: PosBrand.line,
  );

  const radius12 = BorderRadius.all(Radius.circular(12));
  final buttonShape = RoundedRectangleBorder(borderRadius: radius12);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: PosBrand.canvas,
    actionIconTheme: actionIconTheme,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
  );

  return base.copyWith(
    // Smooth, light page changes: a short fade + slide on every platform
    // except iOS, which keeps its native swipe-back transition.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: const {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 2,
      backgroundColor: Colors.white,
      foregroundColor: PosBrand.plum,
      surfaceTintColor: Colors.transparent,
      shadowColor: PosBrand.plum.withValues(alpha: 0.18),
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: PosBrand.plum,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      shape: const Border(bottom: BorderSide(color: PosBrand.line)),
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: PosBrand.line),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: buttonShape,
        padding: buttonPadding,
        elevation: 1,
        shadowColor: PosBrand.plum.withValues(alpha: 0.25),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: buttonShape, padding: buttonPadding),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: buttonShape,
        padding: buttonPadding,
        side: const BorderSide(color: PosBrand.line, width: 1.2),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: PosBrand.plum,
      foregroundColor: Colors.white,
      elevation: 2,
      highlightElevation: 4,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius12),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      side: const BorderSide(color: PosBrand.line),
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: radius12),
    ),
    dividerTheme: const DividerThemeData(color: PosBrand.line, thickness: 1),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: PosBrand.plum.withValues(alpha: 0.94),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
    ),
  );
}
