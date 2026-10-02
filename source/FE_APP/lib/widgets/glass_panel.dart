import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// 뒤가 흐릿하게 비치는 반투명 면.
///
/// 떠 있는 독, 지도 위 검색 줄, 상세 화면의 둥근 버튼처럼 콘텐츠 위에 얹히는
/// 것들이 모두 이 면을 쓴다. 뒤 배경이 밝든 어둡든 [dark] 로 톤만 바꾼다.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.dark = false,
    this.borderRadius = 999,
    this.padding = EdgeInsets.zero,
    this.blur = 18,
    this.elevated = true,
    this.opacity,
  });

  final Widget child;

  /// 어두운 배경 위에 놓이는지. 별자리 탭과 포스터 위에서 켠다.
  final bool dark;

  final double borderRadius;
  final EdgeInsetsGeometry padding;

  /// 뒤를 흐리는 정도. 0 이면 흐림 없이 반투명 면만 그린다.
  ///
  /// 지도처럼 플랫폼 뷰 위에서는 흐림이 비싸거나 먹지 않아 0 으로 둔다.
  final double blur;

  /// 아래에 그림자를 둘지. 면이 콘텐츠 위에 떠 있을 때 켠다.
  final bool elevated;

  /// 면의 불투명도. 지정하지 않으면 톤에 맞는 기본값을 쓴다.
  final double? opacity;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final fill = dark
        ? AppColors.nightSurface.withValues(alpha: opacity ?? 0.72)
        : AppColors.white.withValues(alpha: opacity ?? 0.82);
    final border = dark
        ? AppColors.white.withValues(alpha: 0.14)
        : AppColors.mainText.withValues(alpha: 0.08);

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: border),
      ),
      child: Padding(padding: padding, child: child),
    );

    if (blur > 0) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: surface,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: dark
                      ? Colors.black.withValues(alpha: 0.4)
                      : AppColors.mainText.withValues(alpha: 0.16),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      child: ClipRRect(borderRadius: radius, child: surface),
    );
  }
}

/// 글래스 면 위의 둥근 아이콘 버튼. 포스터·지도 위의 뒤로가기, 찜, 공유 등.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dark = true,
    this.size = 40,
    this.iconSize = 20,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// 어두운 면(포스터 위)에 놓이는지.
  final bool dark;

  final double size;
  final double iconSize;

  /// 주황으로 채운 강조 상태(찜한 상태 등).
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = filled
        ? AppColors.mainText
        : dark
        ? AppColors.white
        : scheme.onSurface;

    final button = SizedBox.square(
      dimension: size,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: iconSize,
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: filled ? scheme.primary : Colors.transparent,
          shape: const CircleBorder(),
        ),
        icon: Icon(icon),
      ),
    );

    if (filled) return button;
    return GlassPanel(
      dark: dark,
      elevated: false,
      blur: 12,
      opacity: dark ? 0.22 : 0.86,
      child: button,
    );
  }
}
