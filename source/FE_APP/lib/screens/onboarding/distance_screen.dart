import 'package:flutter/material.dart';

import '../../models/distance_option.dart';
import '../../services/preferences_store.dart';
import '../../widgets/selectable_chip.dart';
import 'location_screen.dart';
import 'onboarding_scaffold.dart';

/// 온보딩 2단계: 활동 가능 거리(반경) 설정.
///
/// 옵션이 7개의 이산값이고 "거리 제한 없음"이 포함되므로
/// Slider 대신 Chip 을 사용하고, 선택 결과는 상단 요약 카드에 크게 표시한다.
class DistanceScreen extends StatefulWidget {
  const DistanceScreen({super.key, this.isEditing = false});

  final bool isEditing;

  @override
  State<DistanceScreen> createState() => _DistanceScreenState();
}

class _DistanceScreenState extends State<DistanceScreen> {
  final PreferencesStore _store = PreferencesStore.instance;
  late DistanceOption _selected = _store.value.distance;

  String get _baseLabel => _store.value.location?.displayName ?? '현재 위치';

  void _submit() {
    _store.setDistance(_selected);
    if (widget.isEditing) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const LocationScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return OnboardingScaffold(
      step: widget.isEditing ? null : 2,
      title: '오늘 어디까지 갈 수 있나요?',
      description: '추천할 장소의 범위를 설정해주세요.\n가까울수록 지금 바로 나갈 수 있는 경험을 먼저 보여드려요.',
      buttonLabel: widget.isEditing ? '저장' : '다음',
      onNext: _submit,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _RangeSummaryCard(option: _selected, baseLabel: _baseLabel),
            const SizedBox(height: 24),
            Text('이동 가능 반경', style: textTheme.titleSmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                for (final option in DistanceOption.values)
                  SelectableChip(
                    label: option.label,
                    selected: option == _selected,
                    onTap: () => setState(() => _selected = option),
                  ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// 선택된 반경을 문장과 원형 시각화로 보여주는 카드.
class _RangeSummaryCard extends StatelessWidget {
  const _RangeSummaryCard({required this.option, required this.baseLabel});

  final DistanceOption option;
  final String baseLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            _RadiusPreview(fraction: option.fraction, size: 96),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$baseLabel에서',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      option.rangeLabel,
                      key: ValueKey(option),
                      style: textTheme.headlineSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    option.isUnlimited
                        ? '전국의 경험을 모두 추천해요'
                        : '이 범위 안의 경험을 먼저 추천해요',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 반경 크기를 동심원으로 표현한다. [fraction] 은 0.0 ~ 1.0.
class _RadiusPreview extends StatelessWidget {
  const _RadiusPreview({required this.fraction, required this.size});

  final double fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: fraction),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
        builder: (context, value, _) => CustomPaint(
          painter: _RadiusPainter(
            fraction: value,
            ringColor: scheme.outline,
            fillColor: scheme.primary.withValues(alpha: 0.18),
            strokeColor: scheme.primary,
          ),
        ),
      ),
    );
  }
}

class _RadiusPainter extends CustomPainter {
  const _RadiusPainter({
    required this.fraction,
    required this.ringColor,
    required this.fillColor,
    required this.strokeColor,
  });

  final double fraction;
  final Color ringColor;
  final Color fillColor;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ringColor;
    for (final r in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(center, maxRadius * r, ringPaint);
    }

    final radius = maxRadius * fraction.clamp(0.08, 1.0);
    canvas.drawCircle(center, radius, Paint()..color = fillColor);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = strokeColor,
    );
    canvas.drawCircle(center, 4, Paint()..color = strokeColor);
  }

  @override
  bool shouldRepaint(_RadiusPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor;
}
