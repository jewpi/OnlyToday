/// 이미지 에셋 경로 상수.
///
/// 화면 코드에 경로 문자열을 직접 쓰지 않기 위해 한곳에 모은다.
/// 실제 파일은 `frontend/assets/images/` 에 있고 pubspec.yaml 에 등록되어 있다.
abstract final class AppAssets {
  /// 오늘만 마스코트 심볼. 주황 라운드 배경이 이미지에 포함되어 있으므로
  /// 별도의 주황 컨테이너로 감싸지 않는다. 원본 1254x1254.
  static const String appIcon = 'assets/images/app_icon.png';

  /// 카카오 브랜드 심볼(검정 말풍선). 노란 버튼 위에 올린다.
  static const String kakaoSymbol = 'assets/images/kakao_symbol_96.png';

  /// Google 브랜드 G 마크.
  static const String googleG = 'assets/images/google_g_96.png';

  /// 원본 포스터가 없거나 다운로드에 실패했을 때 표시하는 AI 생성 이미지.
  static const String aiFallbackCulture =
      'assets/images/ai_fallback_culture.png';
  static const String aiFallbackActivity =
      'assets/images/ai_fallback_activity.png';
  static const String aiFallbackNature = 'assets/images/ai_fallback_nature.png';
}
