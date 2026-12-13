import 'package:flutter/material.dart';

/// EvacPath palette: RED, ORANGE and YELLOW, each with one job.
///   Red    = danger and alerts (blocked, closed, alarm)  - and the brand mark
///   Orange = action (buttons, selected tab, progress, fire)
///   Yellow = warning and unverified (needs review, earthquake, highlights)
/// Each colour has a bright tone for fills and a deep tone that is readable as
/// text on white (contrast 4.5:1 or more). Green stays only for "exit / safe",
/// because green is the international safety sign for a way out.
class EvacColors {
  // ---- the three theme colours
  static const red = Color(0xFFD62839); // ember red      (white text 5.0:1)
  static const redDeep = Color(0xFF9E1B32); // dark crimson   (white text 7.9:1)
  static const orange = Color(0xFFF2711C); // flame orange   (fills, gradients)
  static const orangeDeep = Color(0xFFC2410C); // burnt orange   (text / buttons, 5.2:1)
  static const yellow = Color(0xFFFFB627); // golden amber   (fills - dark text on it)
  static const yellowDeep = Color(0xFFA86200); // deep amber     (text on white, 4.8:1)
  static const yellowSoft = Color(0xFFFFE6B3); // pale butter    (selected tab, highlights)

  // ---- warm neutrals (so the three colours sit on a calm, warm base)
  static const ink = Color(0xFF2B1B17); // warm near-black text
  static const muted = Color(0xFF7A6A62); // secondary text
  static const canvas = Color(0xFFFFF8F2); // page background (warm cream)
  static const line = Color(0xFFF0E2D6); // borders, empty bars
  static const hall = Color(0xFFF6E6D6); // map: hallways
  static const room = Color(0xFFFBF3EB); // map: rooms
  static const lobby = Color(0xFFFFE6B3); // map: lobby

  // ---- meanings used everywhere (always shown with an icon + words too)
  static const go = Color(0xFF16A34A); // safe way / exit open / confirmed healthy ONLY (safety green)
  static const done = orangeDeep; // training completed / correct answer - deliberately not green
  static const danger = red; // blocked / closed / no way out
  static const fire = orangeDeep;
  static const smoke = Color(0xFF78716C);
  static const quake = yellowDeep;
  static const route = ink; // your escape path: dark line, stands out from every hazard colour

  /// Hero cards: red flowing into orange.
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFC8203A), Color(0xFFD9480F)],
  );

  /// Profile card: deep crimson into ember red.
  static const profileGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6E1224), red],
  );

  /// Avatars: tones from the palette that keep white letters readable.
  static const tones = [red, orangeDeep, redDeep, yellowDeep, Color(0xFFB8470E), Color(0xFFE03A3E)];
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: EvacColors.orange,
    brightness: Brightness.light,
    primary: EvacColors.orangeDeep,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFFFDCC7),
    onPrimaryContainer: const Color(0xFF5A1A00),
    secondary: EvacColors.red,
    onSecondary: Colors.white,
    secondaryContainer: EvacColors.yellowSoft,
    onSecondaryContainer: EvacColors.ink,
    tertiary: EvacColors.yellowDeep,
    onTertiary: Colors.white,
    tertiaryContainer: EvacColors.yellowSoft,
    error: EvacColors.red,
    surface: Colors.white,
    onSurface: EvacColors.ink,
    onSurfaceVariant: EvacColors.muted,
    outline: const Color(0xFFD9C4B4),
    outlineVariant: EvacColors.line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: EvacColors.canvas,
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: EvacColors.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        foregroundColor: EvacColors.orangeDeep,
        side: const BorderSide(color: Color(0xFFE9C9B3), width: 1.4),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: EvacColors.orange,
      linearTrackColor: EvacColors.line,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 70,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      indicatorColor: EvacColors.yellowSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? EvacColors.orangeDeep : EvacColors.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          color: s.contains(WidgetState.selected) ? EvacColors.orangeDeep : EvacColors.muted,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Colors.white,
      indicatorColor: EvacColors.yellowSoft,
      selectedIconTheme: IconThemeData(color: EvacColors.orangeDeep),
      unselectedIconTheme: IconThemeData(color: EvacColors.muted),
      selectedLabelTextStyle: TextStyle(color: EvacColors.orangeDeep, fontWeight: FontWeight.w800),
      unselectedLabelTextStyle: TextStyle(color: EvacColors.muted, fontWeight: FontWeight.w600),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? EvacColors.yellowSoft : Colors.white,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? EvacColors.ink : EvacColors.muted,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(backgroundColor: EvacColors.ink),
    dividerColor: EvacColors.line,
  );
}
