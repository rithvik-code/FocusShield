import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// FocusShield design system: deep neutrals + one vivid accent (electric teal).
class AppTheme {
  AppTheme._();

  static const Color accent = Color(0xFF00E5A8);
  static const Color accentDim = Color(0xFF00B383);

  static const Color neutral900 = Color(0xFF0B0D10);
  static const Color neutral800 = Color(0xFF14171C);
  static const Color neutral700 = Color(0xFF1E222A);
  static const Color neutral600 = Color(0xFF2A303A);
  static const Color neutral400 = Color(0xFF6B7280);
  static const Color neutral200 = Color(0xFFD1D5DB);
  static const Color neutral100 = Color(0xFFF3F4F6);
  static const Color neutral0 = Color(0xFFFFFFFF);

  static const Color danger = Color(0xFFFF5A5F);
  static const Color warning = Color(0xFFFFB020);

  static TextTheme _textTheme(Color base) {
    return TextTheme(
      displayLarge: GoogleFonts.inter(fontSize: 40, fontWeight: FontWeight.w700, color: base, letterSpacing: -1.2),
      headlineMedium: GoogleFonts.inter(fontSize: 24, fontWeight: FontWeight.w600, color: base),
      titleLarge: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w600, color: base),
      titleMedium: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w600, color: base),
      bodyLarge: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w400, color: base),
      bodyMedium: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w400, color: base),
      bodySmall: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w400, color: base),
      labelLarge: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: base),
      labelSmall: GoogleFonts.jetBrainsMono(fontSize: 12, fontWeight: FontWeight.w500, color: base),
    );
  }

  static ThemeData light() {
    const base = neutral900;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(
        primary: accentDim,
        onPrimary: neutral0,
        secondary: neutral700,
        surface: neutral0,
        onSurface: neutral900,
        error: danger,
      ),
      scaffoldBackgroundColor: neutral100,
      textTheme: _textTheme(base),
      appBarTheme: AppBarTheme(
        backgroundColor: neutral0,
        foregroundColor: neutral900,
        elevation: 0,
        titleTextStyle: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w600, color: neutral900),
      ),
      cardTheme: const CardTheme(
        color: neutral0,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentDim,
          foregroundColor: neutral0,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  static ThemeData dark() {
    const base = neutral100;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        onPrimary: neutral900,
        secondary: neutral200,
        surface: neutral800,
        onSurface: neutral100,
        error: danger,
      ),
      scaffoldBackgroundColor: neutral900,
      textTheme: _textTheme(base),
      appBarTheme: AppBarTheme(
        backgroundColor: neutral900,
        foregroundColor: neutral100,
        elevation: 0,
        titleTextStyle: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w600, color: neutral100),
      ),
      cardTheme: const CardTheme(
        color: neutral800,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: neutral900,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
