import 'package:flutter/material.dart';

/// 앱 전체가 공유하는 모션 상수와 접근성 판단.
///
/// 화면마다 duration/curve 를 따로 적으면 앱의 리듬이 흐트러진다.
/// 여기 있는 값만 쓰면 모든 화면이 같은 속도감으로 움직인다.
abstract final class Motion {
  /// 눌림 반응처럼 즉각적이어야 하는 변화.
  static const Duration fast = Duration(milliseconds: 150);

  /// 등장·전환의 기본 속도.
  static const Duration medium = Duration(milliseconds: 380);

  /// 탭 전환처럼 화면 전체가 움직일 때.
  static const Duration slow = Duration(milliseconds: 480);

  /// 목록에서 항목이 차례로 나타날 때의 간격.
  static const Duration stagger = Duration(milliseconds: 70);

  /// 등장 곡선. 빠르게 나타나 부드럽게 멈춘다.
  static const Curve enter = Curves.easeOutCubic;

  /// 강조 전환 곡선(Material 3 emphasized).
  static const Curve emphasized = Cubic(0.2, 0, 0, 1);

  /// 시스템 접근성에서 '동작 줄이기'가 켜져 있는지.
  ///
  /// 켜져 있으면 반복 애니메이션을 멈추고 정지 프레임만 보여준다.
  /// 전정기관이 예민한 사용자에게 끝없이 움직이는 배경은 실제로 불편하다.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// 끝없이 반복되는 배경 모션(오로라, 별 반짝임 등)의 시간축.
///
/// [builder] 는 [period] 마다 0 → 1 을 반복하는 값을 받는다.
/// '동작 줄이기'가 켜져 있으면 [staticFrame] 에 멈춘 채로 한 번만 그린다.
class AmbientBuilder extends StatefulWidget {
  const AmbientBuilder({
    super.key,
    required this.period,
    required this.builder,
    this.child,
    this.staticFrame = 0,
  });

  /// 한 바퀴 도는 데 걸리는 시간.
  final Duration period;

  final ValueWidgetBuilder<double> builder;

  /// 매 프레임 다시 만들 필요가 없는 하위 트리.
  final Widget? child;

  /// 동작을 멈췄을 때 고정할 위상(0~1).
  final double staticFrame;

  @override
  State<AmbientBuilder> createState() => _AmbientBuilderState();
}

class _AmbientBuilderState extends State<AmbientBuilder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AmbientBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.period != oldWidget.period) {
      _controller.duration = widget.period;
      if (_controller.isAnimating) _controller.repeat();
    }
    _sync();
  }

  void _sync() {
    if (Motion.reduced(context)) {
      _controller.stop();
      _controller.value = widget.staticFrame;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) =>
          widget.builder(context, _controller.value, child),
    );
  }
}
