import 'dart:async';

import 'package:flutter/material.dart';

import '../core/motion/motion.dart';

/// 처음 나타날 때 아래에서 살짝 떠오르며 들어온다.
///
/// 화면이 한꺼번에 툭 나타나면 정적인 인쇄물처럼 보인다.
/// 블록마다 [delay] 를 조금씩 늘려 위에서 아래로 흐르게 하면
/// 같은 내용도 살아 움직이는 화면이 된다.
class Entrance extends StatefulWidget {
  const Entrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.rise = 18,
    this.duration = Motion.medium,
  });

  /// [index] 번째 블록에 알맞은 지연을 붙여 만든다.
  ///
  /// 지연이 실행 시점에 정해지므로 const 생성자로는 만들 수 없다.
  static Entrance at(
    int index, {
    Key? key,
    required Widget child,
    double rise = 18,
    Duration duration = Motion.medium,
  }) => Entrance(
    key: key,
    delay: Motion.stagger * index,
    rise: rise,
    duration: duration,
    child: child,
  );

  final Widget child;

  /// 등장 시작까지 기다리는 시간.
  final Duration delay;

  /// 떠오르기 시작하는 높이(px).
  final double rise;

  final Duration duration;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: Motion.enter,
  );

  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 등장은 한 번뿐이다. 테마 변경 등으로 다시 불려도 되돌리지 않는다.
    if (_started) return;
    _started = true;

    if (Motion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, child) {
        final t = _curved.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * widget.rise),
            child: child,
          ),
        );
      },
    );
  }
}
