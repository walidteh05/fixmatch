import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Brand and semantic surfaces. Keep legacy names below as aliases so
  // existing feature screens can adopt the system incrementally.
  static const Color brand = Color(0xFF2563EB);
  static const Color brandHover = Color(0xFF1D4ED8);
  static const Color brandSoft = Color(0xFFEFF6FF);
  static const Color secondary = Color(0xFF0F766E);
  static const Color secondarySoft = Color(0xFFF0FDFA);

  // Surfaces and text
  static const Color background = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceRaised = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF1E293B);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textTertiary = Color(0xFF94A3B8);
  static const Color border = Color(0xFFE2E8F0);
  static const Color borderStrong = Color(0xFFCBD5E1);

  // Status foreground colors and matching subtle surfaces.
  static const Color success = Color(0xFF15803D);
  static const Color successSurface = Color(0xFFF0FDF4);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSurface = Color(0xFFFFFBEB);
  static const Color error = Color(0xFFB91C1C);
  static const Color errorSurface = Color(0xFFFEF2F2);
  static const Color info = Color(0xFF0369A1);
  static const Color infoSurface = Color(0xFFF0F9FF);

  // Customer marketplace accents. These are scoped tokens so other role
  // interfaces can keep their existing visual language.
  static const Color customerBackground = Color(0xFFFAF9F6);
  static const Color customerNavy = Color(0xFF18283B);
  static const Color customerNavySoft = Color(0xFFE9EEF3);
  static const Color customerSand = Color(0xFFC6A66B);
  static const Color customerSandSoft = Color(0xFFF4EFE4);

  // Legacy aliases used by existing screens.
  static const Color primary = brand;
  static const Color primaryLight = Color(0xFF60B1FF);
  static const Color primaryDark = brandHover;
  static const Color primaryGradientStart = Color(0xFF388BFF);
  static const Color primarySurface = brandSoft;
}
