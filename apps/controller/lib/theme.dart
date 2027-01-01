import 'package:flutter/material.dart';

/// Couleurs de NIAL CONTROL. L'ambre sert aux actions, le vert uniquement à « en ligne ».
/// Les mêmes valeurs sont utilisées par la page web d'administration (server/src/ui.ts).
abstract final class Nial {
  static const bg = Color(0xFF0E1416);
  static const surface = Color(0xFF162023);
  static const raised = Color(0xFF1F2C30);
  static const line = Color(0xFF2A393D);
  static const text = Color(0xFFEAF1EF);
  static const muted = Color(0xFF9DB0AE);
  static const accent = Color(0xFFFFB454);
  static const onAccent = Color(0xFF2A1900);
  static const online = Color(0xFF5BD6A4);
  static const danger = Color(0xFFFF8674);

  static const radius = 16.0;

  /// Largeur à partir de laquelle on passe à la disposition « ordinateur / tablette ».
  static const wide = 840.0;
}

ThemeData nialTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Nial.accent, brightness: Brightness.dark).copyWith(
    primary: Nial.accent,
    onPrimary: Nial.onAccent,
    primaryContainer: const Color(0xFF4A3413),
    onPrimaryContainer: const Color(0xFFFFDDB0),
    secondaryContainer: const Color(0xFF3A2F1C),
    onSecondaryContainer: const Color(0xFFFFDDB0),
    surface: Nial.bg,
    onSurface: Nial.text,
    onSurfaceVariant: Nial.muted,
    surfaceContainerLowest: Nial.bg,
    surfaceContainerLow: Nial.surface,
    surfaceContainer: Nial.surface,
    surfaceContainerHigh: Nial.raised,
    surfaceContainerHighest: Nial.raised,
    outline: const Color(0xFF6F8381),
    outlineVariant: Nial.line,
    error: Nial.danger,
    onError: const Color(0xFF3B0A03),
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, scaffoldBackgroundColor: Nial.bg);
  final t = base.textTheme;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    textTheme: t.copyWith(
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: t.bodySmall?.copyWith(color: Nial.muted),
    ),
    appBarTheme: const AppBarTheme(backgroundColor: Nial.bg, scrolledUnderElevation: 0, centerTitle: false),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Nial.surface, height: 68),
    navigationRailTheme: const NavigationRailThemeData(backgroundColor: Nial.surface),
    dividerTheme: const DividerThemeData(color: Nial.line, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 46), shape: shape)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 46), shape: shape, side: const BorderSide(color: Nial.line))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Nial.raised,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Nial.accent, width: 2)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: Nial.raised, contentTextStyle: TextStyle(color: Nial.text)),
    sliderTheme: const SliderThemeData(trackHeight: 4, inactiveTrackColor: Nial.line, overlayShape: RoundSliderOverlayShape(overlayRadius: 18)),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Nial.surface, showDragHandle: true),
  );
}
