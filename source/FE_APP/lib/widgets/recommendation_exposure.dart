import 'dart:async';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../services/reliable_interaction_service.dart';

/// 카드가 절반 이상 보이는 상태로 잠시 유지됐을 때만 노출을 기록한다.
class RecommendationExposure extends StatefulWidget {
  const RecommendationExposure({
    super.key,
    required this.contentId,
    required this.requestId,
    required this.active,
    required this.child,
    this.onExposed,
  });

  static const visibleThreshold = 0.5;
  static const minimumExposure = Duration(milliseconds: 800);

  final String contentId;
  final String requestId;
  final bool active;
  final Widget child;
  final VoidCallback? onExposed;

  @override
  State<RecommendationExposure> createState() => _RecommendationExposureState();
}

class _RecommendationExposureState extends State<RecommendationExposure> {
  Timer? _timer;
  bool _recorded = false;
  double _visibleFraction = 0;

  @override
  void didUpdateWidget(RecommendationExposure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestId != widget.requestId ||
        oldWidget.contentId != widget.contentId) {
      _timer?.cancel();
      _timer = null;
      _recorded = false;
      _visibleFraction = 0;
    }
    if (!widget.active) {
      _timer?.cancel();
      _timer = null;
    } else if (!oldWidget.active) {
      _updateTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _visibilityChanged(VisibilityInfo info) {
    _visibleFraction = info.visibleFraction;
    _updateTimer();
  }

  void _updateTimer() {
    final visible =
        widget.active &&
        _visibleFraction >= RecommendationExposure.visibleThreshold;
    if (!visible || _recorded) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    _timer = Timer(RecommendationExposure.minimumExposure, () {
      _timer = null;
      if (!mounted ||
          !widget.active ||
          _visibleFraction < RecommendationExposure.visibleThreshold) {
        return;
      }
      _recorded = true;
      final onExposed = widget.onExposed;
      if (onExposed != null) {
        onExposed();
        return;
      }
      unawaited(
        ReliableInteractionService.instance.recordVisibleImpression(
          widget.contentId,
          widget.requestId,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: ValueKey('exposure:${widget.requestId}:${widget.contentId}'),
      onVisibilityChanged: _visibilityChanged,
      child: widget.child,
    );
  }
}
