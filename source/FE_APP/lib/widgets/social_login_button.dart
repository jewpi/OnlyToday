import 'package:flutter/material.dart';

/// 소셜 로그인 버튼.
///
/// 브랜드 심볼은 왼쪽에 고정하고 라벨은 버튼 전체 폭 기준으로 가운데 정렬한다.
/// 심볼 길이가 달라도 라벨 위치가 흔들리지 않아 버튼끼리 세로로 잘 정렬된다.
class SocialLoginButton extends StatelessWidget {
  const SocialLoginButton({
    super.key,
    required this.label,
    required this.leading,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
    this.borderColor,
    this.shadowColor,
    this.busy = false,
    this.height = 56,
    this.borderRadius = 16,
  });

  final String label;

  /// 왼쪽에 놓이는 브랜드 심볼. 20~22dp 정도가 적당하다.
  final Widget leading;

  /// `null` 이면 누를 수 없다. 다른 버튼으로 로그인이 진행 중일 때 그렇다.
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;

  /// 버튼 아래 은은한 그림자 색. `null` 이면 그림자를 그리지 않는다.
  final Color? shadowColor;

  /// 이 버튼으로 로그인이 진행 중인지. 심볼 자리에 진행 표시를 놓는다.
  final bool busy;

  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(borderRadius);
    // 누를 수 없는 동안에는 색을 죽여 지금 못 누른다는 걸 보이게 한다.
    final enabled = onPressed != null;

    return Opacity(
      opacity: enabled || busy ? 1 : 0.5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: shadowColor == null
              ? null
              : [
                  BoxShadow(
                    color: shadowColor!,
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Material(
          color: backgroundColor,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: borderColor == null
                    ? null
                    : Border.all(color: borderColor!, width: 1.2),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    // 진행 표시를 심볼 자리에 놓으면 버튼 폭이 흔들리지 않는다.
                    child: busy
                        ? SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: foregroundColor,
                            ),
                          )
                        : leading,
                  ),
                  Text(
                    label,
                    style: textTheme.titleMedium?.copyWith(
                      color: foregroundColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 소셜 로그인 버튼에 쓰는 브랜드 심볼 이미지.
///
/// 에셋이 없어도 버튼 레이아웃이 무너지지 않도록 같은 크기의 빈 자리를 남긴다.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.asset, this.size = 20});

  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Image.asset(
      asset,
      width: size,
      height: size,
      cacheWidth: cacheWidth,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, _, _) => SizedBox.square(dimension: size),
    );
  }
}
