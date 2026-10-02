import 'package:flutter/material.dart';

/// 오늘만 브랜드 컬러 팔레트.
///
/// 화면 코드에서는 가능한 한 `Theme.of(context).colorScheme` 을 사용하고,
/// 이 클래스는 [AppTheme] 구성과 서드파티 브랜드 버튼처럼
/// 테마로 표현하기 어려운 곳에서만 참조한다.
abstract final class AppColors {
  /// 마스코트 캐릭터 주황. 핵심 인터랙션(CTA, 선택 상태, Today Score)에 사용.
  static const Color primaryOrange = Color(0xFFFC8008);

  /// 눌림 상태, 아이콘 등 한 톤 어두운 주황.
  static const Color primaryDark = Color(0xFFE86F00);

  /// 밝은 배경 위에 놓는 작은 주황 글자.
  ///
  /// [primaryOrange] 는 아이보리 위에서 명도 대비가 2.6:1 밖에 안 되어 12~13px
  /// 글자에 쓰면 읽기 어렵다. 이 색은 4.8:1 로 본문 기준(4.5:1)을 넘는다.
  static const Color deepOrange = Color(0xFFB85400);

  /// 선택 배경, 강조 컨테이너에 쓰는 연한 주황.
  static const Color lightOrange = Color(0xFFFFF0DF);

  /// 보조 강조(그라데이션 끝, 세컨더리 배지)에 쓰는 노란빛 주황.
  static const Color accentOrange = Color(0xFFF3A62A);

  /// 기본 화면 배경(아이보리).
  static const Color background = Color(0xFFFFFDF8);

  /// 카드 테두리, 구분선. 주황 기운이 살짝 도는 따뜻한 회색.
  static const Color line = Color(0xFFEFE6D8);

  /// 옛 강조 테두리. 이제는 장식(로그인 화면의 원)에만 쓴다.
  static const Color softBorder = Color(0xFFF8D79A);

  /// 본문 텍스트. 주황 위에 올리는 글자색이기도 하다.
  ///
  /// 주황 위 흰 글자는 대비가 2.6:1 이라 작은 글자에 못 쓴다. 먹색은 6.6:1.
  static const Color mainText = Color(0xFF191816);

  /// 보조 텍스트, 비활성 아이콘. 아이보리 위 대비 6.2:1.
  static const Color secondaryText = Color(0xFF66605A);

  static const Color white = Color(0xFFFFFFFF);

  // ---- 별자리 탭(밤) ----

  /// 우주 배경의 바탕색.
  static const Color night = Color(0xFF070A14);

  /// 밤 배경 위 카드·독 같은 면.
  static const Color nightSurface = Color(0xFF10152A);

  /// 성운의 보랏빛. 주황과 섞여 밤하늘의 깊이를 만든다.
  static const Color nightViolet = Color(0xFF5D48D6);

  /// 어두운 배경 위의 주황. 별빛처럼 밝힌 톤이라 작은 글자에도 읽힌다.
  static const Color star = Color(0xFFFFB36B);

  // ---- 서드파티 로그인 브랜드 컬러 (테마 외부) ----
  static const Color kakaoYellow = Color(0xFFFEE500);
  static const Color kakaoText = Color(0xFF191919);
}
