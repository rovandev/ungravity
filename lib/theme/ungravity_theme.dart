import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

class UG {
  // Deep Obsidian Canvas & Elevated Surfaces (No purple-on-dark tropes)
  static const Color bg = Color(0xFF090B0F);
  static const Color surface1 = Color(0xFF10141B);
  static const Color surface2 = Color(0xFF161C26);
  static const Color surface3 = Color(0xFF1E2633);
  static const Color border = Color(0xFF232C3B);
  static const Color borderSubtle = Color(0xFF1A212E);

  // Typography Colors
  static const Color textPrimary = Color(0xFFF0F4F8);
  static const Color textSecondary = Color(0xFF8B97AA);
  static const Color textMuted = Color(0xFF566275);

  // Precision Accents
  static const Color accent = Color(0xFF38BDF8); // Electric Ice Cyan
  static const Color accentSoft = Color(0x1F38BDF8);
  static const Color live = Color(0xFF22C55E); // Emerald GPU Active
  static const Color liveSoft = Color(0x1F22C55E);
  static const Color warn = Color(0xFFF59E0B); // Amber Thinking/Tool
  static const Color warnSoft = Color(0x1FF59E0B);
  static const Color danger = Color(0xFFF43F5E); // Coral Stop/Error
  static const Color dangerSoft = Color(0x1FF43F5E);

  static TextStyle mono({
    double size = 12.5,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w400,
    double height = 1.45,
  }) =>
      GoogleFonts.jetBrainsMono(
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: height,
      );

  static TextStyle sans({
    double size = 14,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w400,
    double height = 1.4,
    double? letterSpacing,
  }) =>
      GoogleFonts.inter(
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
      );

  static TextStyle display({
    double size = 22,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w700,
    double letterSpacing = -0.5,
  }) =>
      GoogleFonts.spaceGrotesk(
        fontSize: size,
        color: color,
        fontWeight: weight,
        letterSpacing: letterSpacing,
      );

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        secondary: accent,
        surface: surface1,
        error: danger,
        onPrimary: Color(0xFF06131C),
        onSecondary: Color(0xFF06131C),
        onSurface: textPrimary,
        onError: Colors.white,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: const DividerThemeData(
        color: borderSubtle,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface1,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent, width: 1.4),
        ),
        hintStyle: sans(size: 13.5, color: textMuted),
        labelStyle: sans(size: 13, color: textSecondary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface3,
        contentTextStyle: sans(size: 13, color: textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: border),
        ),
      ),
    );
  }
}
