import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/app/theme/app_colors.dart';
import 'package:fixmatch/app/theme/app_radii.dart';
import 'package:fixmatch/app/theme/app_spacing.dart';
import 'package:fixmatch/app/theme/app_text_styles.dart';
import 'package:fixmatch/app/theme/app_theme.dart';

void main() {
  group('AppTheme', () {
    test('provides a Material 3 light theme with semantic colors', () {
      final theme = AppTheme.lightTheme;

      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, AppColors.brand);
      expect(theme.colorScheme.secondary, AppColors.secondary);
      expect(theme.colorScheme.error, AppColors.error);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.cardTheme.color, AppColors.surface);
      expect(theme.inputDecorationTheme.filled, isTrue);
    });

    test('exposes the shared typography hierarchy through ThemeData', () {
      final textTheme = AppTheme.lightTheme.textTheme;

      expect(textTheme.displayLarge?.fontSize, AppTextStyles.display.fontSize);
      expect(
        textTheme.headlineLarge?.fontSize,
        AppTextStyles.headingLarge.fontSize,
      );
      expect(textTheme.bodyMedium?.fontSize, AppTextStyles.bodyMedium.fontSize);
      expect(textTheme.labelSmall?.fontSize, AppTextStyles.labelSmall.fontSize);
      expect(textTheme.headlineLarge?.color, AppTextStyles.headingLarge.color);
    });

    test('legacy brand names remain aligned with semantic tokens', () {
      expect(AppColors.primary, AppColors.brand);
      expect(AppColors.primaryDark, AppColors.brandHover);
      expect(AppColors.primarySurface, AppColors.brandSoft);
    });
  });

  test('spacing and radius scales are ordered and reusable', () {
    expect([
      AppSpacing.xxs,
      AppSpacing.xs,
      AppSpacing.sm,
      AppSpacing.md,
      AppSpacing.lg,
      AppSpacing.xl,
      AppSpacing.xxl,
      AppSpacing.xxxl,
      AppSpacing.section,
    ], orderedEquals([4, 8, 12, 16, 20, 24, 32, 40, 48]));
    expect(AppRadii.xs, lessThan(AppRadii.sm));
    expect(AppRadii.sm, lessThan(AppRadii.md));
    expect(AppRadii.md, lessThan(AppRadii.lg));
    expect(AppRadii.lg, lessThan(AppRadii.xl));
    expect(AppRadii.pill, greaterThan(AppRadii.xl));
  });
}
