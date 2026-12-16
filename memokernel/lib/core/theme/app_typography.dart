import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Centralized typography system using Plus Jakarta Sans (UI) & JetBrains Mono (code/IDs).
/// Change fonts here to update typography across the entire app.
abstract final class AppTypography {
  static TextTheme _baseThemeForLocale(String? localeCode) {
    return switch (localeCode?.toLowerCase()) {
      'bn' => GoogleFonts.hindSiliguriTextTheme(),
      'ar' => GoogleFonts.cairoTextTheme(),
      'hi' => GoogleFonts.notoSansDevanagariTextTheme(),
      'zh' => GoogleFonts.notoSansScTextTheme(),
      _ => GoogleFonts.plusJakartaSansTextTheme(),
    };
  }

  static TextTheme buildTextTheme(
    Color primary,
    Color secondary, {
    String? localeCode,
  }) {
    final base = _baseThemeForLocale(localeCode).apply(
      bodyColor: primary,
      displayColor: primary,
    );
    return base.copyWith(
      headlineMedium: base.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.5,
      ),
      titleLarge: base.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.3,
      ),
      titleMedium: base.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      titleSmall: base.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyLarge: base.bodyLarge?.copyWith(
        color: primary,
        height: 1.45,
      ),
      bodyMedium: base.bodyMedium?.copyWith(
        color: secondary,
        height: 1.45,
      ),
      bodySmall: base.bodySmall?.copyWith(
        color: secondary,
      ),
      labelLarge: base.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      labelMedium: base.labelMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      labelSmall: base.labelSmall?.copyWith(
        color: secondary,
      ),
    );
  }

  static TextStyle mono({
    double fontSize = 12,
    Color? color,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }
}
