import 'package:flutter/material.dart';

import '../core/constants/app_assets.dart';

/// 오늘만 마스코트 심볼.
///
/// 에셋 이미지에 주황 라운드 배경이 이미 포함되어 있어
/// 별도의 배경 컨테이너 없이 그대로 그리고, 뒤에 은은한 주황 글로우만 둔다.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72, this.showGlow = true});

  final double size;

  /// 심볼 뒤에 깔리는 주황 글로우 표시 여부.
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 원본이 1254px 이므로 표시 크기에 맞춰 디코딩해 메모리 사용을 줄인다.
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showGlow)
            Container(
              width: size * 0.92,
              height: size * 0.92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.28),
                    blurRadius: size * 0.42,
                    spreadRadius: size * 0.02,
                    offset: Offset(0, size * 0.1),
                  ),
                ],
              ),
            ),
          Image.asset(
            AppAssets.appIcon,
            width: size,
            height: size,
            cacheWidth: cacheWidth,
            filterQuality: FilterQuality.medium,
            // 에셋 누락 시에도 화면이 깨지지 않도록 대체 마크를 그린다.
            errorBuilder: (context, _, _) => _FallbackMark(size: size),
          ),
        ],
      ),
    );
  }
}

/// 이미지 로드 실패 시 쓰는 대체 심볼.
class _FallbackMark extends StatelessWidget {
  const _FallbackMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.secondary],
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(
        Icons.local_activity_rounded,
        color: scheme.onPrimary,
        size: size * 0.55,
      ),
    );
  }
}
