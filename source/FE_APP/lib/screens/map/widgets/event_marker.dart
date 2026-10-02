import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../models/interest_category.dart';

/// 지도 위의 행사 핀.
///
/// 카테고리 아이콘을 담은 물방울 모양이다. 선택된 핀만 커지고 진해져서,
/// 핀이 빽빽한 곳에서도 지금 보고 있는 것이 어느 것인지 알 수 있다.
///
/// 지도에는 위젯이 아니라 이 위젯을 구운 그림이 올라간다
/// (`KImage.fromWidget`). 그래서 누르는 일은 네이티브 Poi 가 맡고, 여기에는
/// 제스처도 애니메이션도 두지 않는다. 한 장의 그림으로 말이 되어야 한다.
class EventMarker extends StatelessWidget {
  const EventMarker({
    super.key,
    required this.category,
    required this.selected,
    this.poster,
  });

  final InterestCategory category;
  final bool selected;

  /// 원 안에 채울 포스터.
  ///
  /// 그림으로 구워지는 위젯이라 여기서 네트워크를 기다릴 수 없다. 부르는 쪽이
  /// 미리 받아 둔 것을 넘긴다. 없으면 카테고리 아이콘으로 돌아간다.
  final ui.Image? poster;

  /// 포스터를 넣을 때 원 테두리가 남도록 안쪽으로 들이는 정도.
  static const double _posterInset = 3;

  /// 핀 하나가 차지하는 크기. 지도에 넘길 그림 크기와 같아야 한다.
  static const double width = 44;
  static const double height = 52;

  /// 선택된 핀을 키우는 비율.
  ///
  /// 그림은 정해진 상자 안에 구워지므로, 키우려면 상자째 키워서 그린다.
  /// 상자만 키우고 그림이 그대로면 여백만 늘어 꼭짓점이 어긋난다.
  static const double selectedScale = 1.15;

  /// [selected] 에 따라 실제로 구워야 할 크기.
  static Size sizeOf({required bool selected}) => selected
      ? const Size(width * selectedScale, height * selectedScale)
      : const Size(width, height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = sizeOf(selected: selected);

    final scale = size.width / width;

    return CustomPaint(
      painter: _PinPainter(
        fill: selected ? scheme.primary : scheme.surfaceContainerLowest,
        border: scheme.primary,
        shadow: scheme.onSurface.withValues(alpha: 0.22),
        // 포스터가 원을 덮으면 채움색이 보이지 않는다. 고른 핀임을 알리는 것이
        // 테두리뿐이므로 두껍게 그린다.
        borderWidth: (selected ? 3.2 : 1.6) * scale,
      ),
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: poster == null
            ? Padding(
                // 아래 꼬리를 뺀 원 부분에 아이콘을 담는다.
                padding: EdgeInsets.only(bottom: 12 * size.height / height),
                child: Icon(
                  category.icon,
                  size: 19 * scale,
                  color: selected ? scheme.onPrimary : scheme.primary,
                ),
              )
            : Padding(
                // 원에 내접하는 정사각형만 남겨 포스터를 동그랗게 자른다.
                // 아래쪽은 꼬리 높이까지 함께 덜어낸다.
                padding: EdgeInsets.fromLTRB(
                  _posterInset * scale,
                  _posterInset * scale,
                  _posterInset * scale,
                  size.height - size.width + _posterInset * scale,
                ),
                child: ClipOval(
                  child: RawImage(image: poster, fit: BoxFit.cover),
                ),
              ),
      ),
    );
  }
}

/// 아래로 뾰족한 물방울.
class _PinPainter extends CustomPainter {
  const _PinPainter({
    required this.fill,
    required this.border,
    required this.shadow,
    required this.borderWidth,
  });

  final Color fill;
  final Color border;
  final Color shadow;
  final double borderWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    final tip = Offset(radius, size.height);

    // 꼬리 치수는 상자 크기에 비례해서 잡는다. 고정값으로 두면 선택된 핀을
    // 키워 구울 때 원만 커지고 꼬리는 그대로라 모양이 달라진다.
    // 기준 크기(44x52)에서는 각각 7, 12 로 떨어진다.
    final tailHalfWidth = size.width * (7 / EventMarker.width);
    final tailTop = radius + size.height * (12 / EventMarker.height);

    // 원과 꼬리를 한 덩어리로 만든다. 따로 그리면 이음매에 금이 보인다.
    final path = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));
    path.moveTo(radius - tailHalfWidth, tailTop);
    path.lineTo(tip.dx, tip.dy);
    path.lineTo(radius + tailHalfWidth, tailTop);
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.border != border ||
      oldDelegate.shadow != shadow ||
      oldDelegate.borderWidth != borderWidth;
}

/// 사용자의 기준 위치 표시.
class OriginMarker extends StatelessWidget {
  const OriginMarker({super.key});

  static const double size = 22;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.secondary,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.surfaceContainerLowest, width: 3),
        boxShadow: [
          BoxShadow(
            color: scheme.onSurface.withValues(alpha: 0.25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

/// 단말 GPS 로 잡은 지금 위치.
///
/// 기준 위치와 다른 모양이어야 한다. 온보딩에서 고른 '추천 기준' 과
/// 지금 서 있는 곳은 다를 수 있고, 둘이 같아 보이면 사용자가 헷갈린다.
class CurrentLocationMarker extends StatelessWidget {
  const CurrentLocationMarker({super.key});

  static const double size = 26;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      alignment: Alignment.center,
      children: [
        // 바깥 번짐이 있어야 지도 위에서 눈에 띈다.
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.22),
            shape: BoxShape.circle,
          ),
        ),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: scheme.primary,
            shape: BoxShape.circle,
            border: Border.all(
              color: scheme.surfaceContainerLowest,
              width: 2.5,
            ),
          ),
        ),
      ],
    );
  }
}
