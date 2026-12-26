import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Pixel-faithful Antigravity mobile palette & typography tokens (pure matte obsidian/zinc).
class UG {
  // Pure matte black-charcoal canvas (zero cool blue-slate tint)
  static const Color bg = Color(0xFF09090B);
  static const Color bgPure = Color(0xFF050506);
  static const Color drawerBg = Color(0xFF070709);
  static const Color surface1 = Color(0xFF121215);
  static const Color surface2 = Color(0xFF18181B);
  static const Color surface3 = Color(0xFF222227);
  static const Color composerBg = Color(0xFF141416);
  static const Color codeInlineBg = Color(0xFF1E2025);
  static const Color border = Color(0xFF27272A);
  static const Color borderSubtle = Color(0xFF1A1A1E);

  // Typography (matching Antigravity mobile screenshot exactly)
  static const Color textPrimary = Color(0xFFE4E4E7);
  static const Color textBright = Color(0xFFF4F4F5);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);
  static const Color inlineCodeText = Color(0xFF8CB4FF);

  // Crisp signature accents
  static const Color accent = Color(0xFF60A5FA);
  static const Color accentSoft = Color(0x1C60A5FA);
  static const Color whiteBtn = Color(0xFFFFFFFF);
  static const Color live = Color(0xFF22C55E);
  static const Color liveSoft = Color(0x1A22C55E);
  static const Color warn = Color(0xFFF59E0B);
  static const Color warnSoft = Color(0x1AF59E0B);
  static const Color danger = Color(0xFFF43F5E);
  static const Color dangerSoft = Color(0x1AF43F5E);
  static const Color diffAdd = Color(0xFF4ADE80);
  static const Color diffDel = Color(0xFFF87171);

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
    double size = 15,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w400,
    double height = 1.5,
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
    Color color = textBright,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = -0.3,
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
        onPrimary: Color(0xFF09090B),
        onSecondary: Color(0xFF06131C),
        onSurface: textBright,
        onError: Colors.white,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: textPrimary,
        displayColor: textBright,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: drawerBg,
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
          borderSide: const BorderSide(color: Color(0xFF52525B), width: 1.2),
        ),
        hintStyle: sans(size: 14, color: textMuted),
        labelStyle: sans(size: 13, color: textSecondary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface2,
        contentTextStyle: sans(size: 13, color: textBright),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: border),
        ),
      ),
    );
  }
}
