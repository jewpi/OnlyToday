import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// 오늘만 테마.
///
/// 앱 전체는 아이보리 바탕의 [light] 를 쓴다. 별자리 탭만 우주 배경 위에
/// 놓이므로 같은 위젯이 어두운 면에서도 읽히도록 [night] 를 따로 둔다.
/// 시스템 다크 모드는 지원하지 않는다.
abstract final class AppTheme {
  /// 브랜드 팔레트를 Material 3 [ColorScheme] 역할에 매핑한다.
  ///
  /// - primary / onPrimary     : 주황 채움 위 먹색 글자 (CTA, 선택 상태)
  /// - primaryContainer        : 연한 주황 (배지 배경, 강조 박스)
  /// - tertiary                : 밝은 배경 위 작은 주황 글자 (추천 이유, 링크)
  /// - surface                 : 아이보리 배경
  /// - surfaceContainerLowest  : 카드 흰색
  /// - outline                 : 카드 테두리
  /// - onSurfaceVariant        : 보조 텍스트
  static ColorScheme get lightColorScheme {
    final seeded = ColorScheme.fromSeed(
      seedColor: AppColors.primaryOrange,
      brightness: Brightness.light,
    );
    return seeded.copyWith(
      primary: AppColors.primaryOrange,
      onPrimary: AppColors.mainText,
      primaryContainer: AppColors.lightOrange,
      onPrimaryContainer: AppColors.deepOrange,
      secondary: AppColors.accentOrange,
      onSecondary: AppColors.mainText,
      secondaryContainer: AppColors.lightOrange,
      onSecondaryContainer: AppColors.deepOrange,
      tertiary: AppColors.deepOrange,
      onTertiary: AppColors.white,
      tertiaryContainer: AppColors.lightOrange,
      onTertiaryContainer: AppColors.deepOrange,
      surface: AppColors.background,
      onSurface: AppColors.mainText,
      onSurfaceVariant: AppColors.secondaryText,
      surfaceContainerLowest: AppColors.white,
      surfaceContainerLow: AppColors.background,
      surfaceContainer: AppColors.lightOrange,
      surfaceContainerHigh: AppColors.lightOrange,
      surfaceContainerHighest: AppColors.line,
      outline: AppColors.line,
      outlineVariant: AppColors.line,
      surfaceTint: Colors.transparent,
    );
  }

  /// 별자리 탭의 우주 배경 위에서 쓰는 역할 매핑.
  ///
  /// 카드·배지·버튼이 같은 코드로 어두운 면에서도 읽히게 한다.
  static ColorScheme get nightColorScheme {
    const white = AppColors.white;
    return const ColorScheme.dark().copyWith(
      primary: AppColors.primaryOrange,
      onPrimary: AppColors.mainText,
      primaryContainer: const Color(0xFF33261A),
      onPrimaryContainer: AppColors.star,
      secondary: AppColors.star,
      onSecondary: AppColors.mainText,
      secondaryContainer: const Color(0xFF33261A),
      onSecondaryContainer: AppColors.star,
      tertiary: AppColors.star,
      onTertiary: AppColors.mainText,
      tertiaryContainer: const Color(0xFF33261A),
      onTertiaryContainer: AppColors.star,
      surface: AppColors.night,
      onSurface: white,
      onSurfaceVariant: const Color(0xB3FFFFFF),
      surfaceContainerLowest: AppColors.nightSurface,
      surfaceContainerLow: const Color(0xFF0C1020),
      surfaceContainer: const Color(0xFF1A2038),
      surfaceContainerHigh: const Color(0xFF232A48),
      surfaceContainerHighest: const Color(0xFF2C3454),
      outline: const Color(0x2EFFFFFF),
      outlineVariant: const Color(0x1AFFFFFF),
      surfaceTint: Colors.transparent,
    );
  }

  static ThemeData get light => _build(lightColorScheme);

  static ThemeData get night => _build(nightColorScheme);

  static ThemeData _build(ColorScheme scheme) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: scheme.brightness,
      fontFamily: AppTypography.body,
    );

    final textTheme = base.textTheme
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface)
        .copyWith(
          headlineLarge: base.textTheme.headlineLarge?.copyWith(
            fontSize: 36,
            fontWeight: FontWeight.w700,
            height: 1.1,
            letterSpacing: -1.1,
          ),
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.2,
            letterSpacing: -0.8,
          ),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            height: 1.25,
            letterSpacing: -0.6,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
          titleSmall: base.textTheme.titleSmall?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.5),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
          bodySmall: base.textTheme.bodySmall?.copyWith(
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          labelMedium: base.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          labelSmall: base.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        );

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );

    return base.copyWith(
      textTheme: textTheme,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      iconTheme: IconThemeData(color: scheme.onSurface),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        selectedColor: scheme.primary,
        side: BorderSide(color: scheme.outline),
        shape: const StadiumBorder(),
        showCheckmark: false,
        labelStyle: textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onPrimary,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.outlineVariant,
          disabledForegroundColor: scheme.onSurfaceVariant,
          minimumSize: const Size.fromHeight(56),
          shape: buttonShape,
          textStyle: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          backgroundColor: scheme.surfaceContainerLowest,
          side: BorderSide(color: scheme.outline),
          minimumSize: const Size.fromHeight(56),
          shape: buttonShape,
          textStyle: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.tertiary,
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: scheme.onSurface),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.mainText,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: AppColors.white,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
    );
  }
}
