import 'package:flutter/material.dart';

import '../core/motion/motion.dart';

/// 내용이 오기 전 자리를 지키는 회색 블록.
///
/// 빙글빙글 도는 표시 하나만 띄우면 화면이 무엇으로 채워질지 알 수 없다.
/// 올 내용과 같은 모양을 미리 깔아 두면 기다림이 짧게 느껴지고,
/// 도착했을 때 화면이 덜컥 뛰지 않는다.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 7});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.onSurface.withValues(alpha: 0.06);
    final highlight = scheme.onSurface.withValues(alpha: 0.02);

    return RepaintBoundary(
      child: AmbientBuilder(
        period: const Duration(milliseconds: 1400),
        staticFrame: 0.5,
        builder: (context, t, _) {
          // 빛이 왼쪽에서 오른쪽으로 한 번 지나간다.
          final center = -0.4 + t * 1.8;
          const band = 0.34;
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                colors: [base, highlight, base],
                stops: [
                  (center - band).clamp(0.0, 1.0),
                  center.clamp(0.0, 1.0),
                  (center + band).clamp(0.0, 1.0),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 추천 카드 자리를 지키는 뼈대.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.width});

  final double? width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SkeletonBox(width: 54, height: 20, radius: 8),
                  const SizedBox(width: 6),
                  const SkeletonBox(width: 62, height: 20, radius: 8),
                ],
              ),
              const SizedBox(height: 14),
              const SkeletonBox(height: 16),
              const SizedBox(height: 7),
              const SkeletonBox(width: 150, height: 16),
              const SizedBox(height: 12),
              const SkeletonBox(width: 120, height: 12),
              const Spacer(),
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 12),
              const SkeletonBox(width: 88, height: 22, radius: 9),
            ],
          ),
        ),
      ),
    );
  }
}
