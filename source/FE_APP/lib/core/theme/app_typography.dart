import 'package:flutter/material.dart';

/// 앱이 쓰는 글꼴.
///
/// 본문과 제목은 IBM Plex Sans KR 하나로 굵기 차이만 준다. 별자리 탭의 제목만
/// 세리프(Hahmlet)로 바꿔 밤하늘 위에서 다른 결을 낸다.
abstract final class AppTypography {
  /// pubspec 에 등록한 본문 글꼴 이름.
  static const String body = 'IBMPlexSansKR';

  /// 별자리 탭 제목 글꼴. 가변 폰트 하나라 굵기는 [night] 가 축으로 지정한다.
  static const String nightFamily = 'Hahmlet';

  /// 밤하늘 위에 놓는 세리프 제목.
  ///
  /// 가변 폰트는 `fontWeight` 만으로는 굵기가 바뀌지 않아 `wght` 축을 직접 준다.
  static TextStyle night({
    double size = 44,
    double weight = 500,
    Color color = Colors.white,
    double height = 1.08,
    double letterSpacing = -1,
  }) {
    return TextStyle(
      fontFamily: nightFamily,
      fontSize: size,
      height: height,
      letterSpacing: letterSpacing,
      color: color,
      fontVariations: [FontVariation('wght', weight)],
    );
  }
}
