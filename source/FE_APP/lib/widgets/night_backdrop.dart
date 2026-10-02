import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/motion/motion.dart';
import '../core/theme/app_colors.dart';

/// 별자리 탭의 우주 배경.
///
/// 짙은 남색 바탕에 주황·보라 성운이 번지고 별이 느리게 깜빡인다.
/// '동작 줄이기'가 켜져 있으면 별은 멈춘 채 한 번만 그린다.
class NightBackdrop extends StatelessWidget {
  const NightBackdrop({super.key, this.child, this.starCount = 110});

  /// 배경 위에 올릴 콘텐츠.
  final Widget? child;

  final int starCount;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: AppColors.night),
        const IgnorePointer(child: CustomPaint(painter: _NebulaPainter())),
        // 별은 매 프레임 다시 그려진다. 경계를 두어 위에 올린 콘텐츠와
        // 바깥 화면까지 함께 다시 그리지 않게 한다.
        IgnorePointer(
          child: RepaintBoundary(
            child: AmbientBuilder(
              period: const Duration(seconds: 7),
              staticFrame: 0.3,
              builder: (context, t, _) => CustomPaint(
                painter: _StarsPainter(t: t, count: starCount),
              ),
            ),
          ),
        ),
        if (child != null) RepaintBoundary(child: child),
      ],
    );
  }
}

/// 성운. 큼직한 원형 그라데이션 넷을 흐리게 겹친다.
class _NebulaPainter extends CustomPainter {
  const _NebulaPainter();

  static const List<(double, double, double, Color, double)> _glows = [
    // (가로 비율, 세로 비율, 반지름 비율, 색, 세기)
    (0.86, 0.06, 0.62, AppColors.primaryOrange, 0.40),
    (0.10, 0.36, 0.72, AppColors.nightViolet, 0.42),
    (0.62, 0.60, 0.50, AppColors.star, 0.14),
    (0.50, 1.02, 0.80, AppColors.nightSurface, 1.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, y, r, color, strength) in _glows) {
      final center = Offset(size.width * x, size.height * y);
      final radius = size.width * r;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: strength),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_NebulaPainter oldDelegate) => false;
}

/// 별. 자리는 고정, 밝기만 저마다의 위상으로 숨 쉰다.
class _StarsPainter extends CustomPainter {
  const _StarsPainter({required this.t, required this.count});

  /// 0~1 을 반복하는 위상.
  final double t;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    // 같은 씨앗이면 같은 하늘. 프레임마다 별이 자리를 옮기면 안 된다.
    final random = math.Random(20260921);
    final paint = Paint();

    for (var i = 0; i < count; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final radius = 0.6 + random.nextDouble() * 1.1;
      final phase = random.nextDouble();
      final warm = random.nextDouble() < 0.18;
      final base = 0.45 + random.nextDouble() * 0.4;

      final twinkle = 0.5 + 0.5 * math.sin(2 * math.pi * (t + phase));
      final alpha = (base * (0.55 + 0.45 * twinkle)).clamp(0.0, 1.0);
      paint.color = (warm ? AppColors.star : Colors.white).withValues(
        alpha: alpha,
      );
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(_StarsPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.count != count;
}
