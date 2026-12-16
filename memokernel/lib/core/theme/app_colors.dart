import 'package:flutter/material.dart';

/// Centralized MemoKernel color palette (Warm Emerald & Gold — Light + Obsidian Dark).
abstract final class AppColors {
  // Brand Emerald
  static const Color emeraldPrimary = Color(0xFF15803D);
  static const Color emeraldDark = Color(0xFF166534);
  static const Color emeraldDeep = Color(0xFF14532D);
  static const Color emeraldLight = Color(0xFF22C55E);
  static const Color emeraldSoft = Color(0xFFECFDF3);
  static const Color emeraldSoftDark = Color(0xFF132A1E);

  // Brand Warm Gold
  static const Color goldPrimary = Color(0xFFB45309);
  static const Color goldLight = Color(0xFFF59E0B);
  static const Color goldSoft = Color(0xFFFEF7E6);
  static const Color goldSoftDark = Color(0xFF2A2112);

  // Light Mode Surfaces & Ink
  static const Color lightCanvas = Color(0xFFFBF9F3);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFE7E2D4);
  static const Color lightInkPrimary = Color(0xFF14211A);
  static const Color lightInkSecondary = Color(0xFF4B5C52);
  static const Color lightInkMuted = Color(0xFF7B8B81);

  // Dark Mode Surfaces & Ink (Obsidian Emerald)
  static const Color darkCanvas = Color(0xFF09110D);
  static const Color darkSurface = Color(0xFF111C16);
  static const Color darkInput = Color(0xFF17261E);
  static const Color darkBorder = Color(0xFF22362B);
  static const Color darkInkPrimary = Color(0xFFF1F7F3);
  static const Color darkInkSecondary = Color(0xFFB3C7BA);
  static const Color darkInkMuted = Color(0xFF7A9485);

  // Semantic Status
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color danger = Color(0xFFDC2626);
  static const Color info = Color(0xFF0284C7);
}
