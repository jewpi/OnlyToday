import 'package:flutter/material.dart';

import '../core/motion/motion.dart';

/// 누르는 동안 살짝 눌리는 반응을 주는 감싸개.
///
/// 제스처 경쟁(arena)에 끼어들지 않는 [Listener] 로 포인터만 관찰하기 때문에,
/// 안쪽의 [InkWell] 물결이나 바깥 스크롤을 가로채지 않는다.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.scale = 0.972,
    this.enabled = true,
  });

  final Widget child;

  /// 눌렸을 때의 배율.
  final double scale;

  final bool enabled;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && !Motion.reduced(context);

    return Listener(
      onPointerDown: active ? (_) => _set(true) : null,
      onPointerUp: active ? (_) => _set(false) : null,
      onPointerCancel: active ? (_) => _set(false) : null,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Motion.fast,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
