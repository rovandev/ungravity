import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Authentic Antigravity-inspired obsidian palette & typography tokens.
class UG {
  // Pitch-black / ultra-deep obsidian canvas (no blue-slate box soup)
  static const Color bg = Color(0xFF0A0B0E);
  static const Color bgPure = Color(0xFF050608);
  static const Color surface1 = Color(0xFF111216);
  static const Color surface2 = Color(0xFF17191E);
  static const Color surface3 = Color(0xFF20232B);
  static const Color composerBg = Color(0xFF14151A);
  static const Color codeInlineBg = Color(0xFF1A1D24);
  static const Color border = Color(0xFF262932);
  static const Color borderSubtle = Color(0xFF1B1D24);

  // Typography
  static const Color textPrimary = Color(0xFFF3F4F6);
  static const Color textSecondary = Color(0xFF9CA3AF);
  static const Color textMuted = Color(0xFF626875);
  static const Color inlineCodeText = Color(0xFFA5D6FF);

  // Crisp signature accents
  static const Color accent = Color(0xFF38BDF8);
  static const Color accentSoft = Color(0x1C38BDF8);
  static const Color whiteBtn = Color(0xFFF5F7FA);
  static const Color live = Color(0xFF22C55E);
  static const Color liveSoft = Color(0x1A22C55E);
  static const Color warn = Color(0xFFF59E0B);
  static const Color warnSoft = Color(0x1AF59E0B);
  static const Color danger = Color(0xFFF43F5E);
  static const Color dangerSoft = Color(0x1AF43F5E);
  static const Color diffAdd = Color(0xFF4ADE80);
  static const Color diffDel = Color(0xFFFB7185);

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
    double size = 14.5,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w400,
    double height = 1.48,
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
    double size = 20,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = -0.35,
  }) =>
      GoogleFonts.inter(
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
        primary: whiteBtn,
        secondary: accent,
        surface: surface1,
        error: danger,
        onPrimary: Color(0xFF090A0D),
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
      drawerTheme: const DrawerThemeData(
        backgroundColor: bgPure,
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
          borderSide: const BorderSide(color: Color(0xFF4B5563), width: 1.2),
        ),
        hintStyle: sans(size: 14, color: textMuted),
        labelStyle: sans(size: 13, color: textSecondary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface2,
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
