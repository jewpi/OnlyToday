/// 소셜 로그인 제공자.
enum AuthProvider {
  kakao('카카오'),
  google('Google');

  const AuthProvider(this.label);

  /// 화면에 쓰는 이름. 예: `카카오로 로그인했어요`
  final String label;

  static final Map<String, AuthProvider> _byName = values.asNameMap();

  static AuthProvider? fromName(String? name) => _byName[name];
}

/// 로그인한 사용자.
///
/// 로그인 완료 뒤에는 [id]가 소셜 제공자 ID가 아니라 오늘만 서버의 내부 계정
/// ID다. 제공자 토큰과 오늘만 세션 토큰은 이 모델에 넣지 않는다.
class AppUser {
  const AppUser({
    required this.id,
    required this.nickname,
    required this.provider,
    this.profileImageUrl,
  });

  /// 오늘만 서버가 발급한 내부 사용자 식별자.
  final String id;

  final String nickname;

  /// 프로필 사진 주소. 설정하지 않은 사용자도 있어 `null` 일 수 있다.
  final String? profileImageUrl;

  final AuthProvider provider;

  Map<String, Object?> toJson() => {
    'id': id,
    'nickname': nickname,
    'profileImageUrl': profileImageUrl,
    'provider': provider.name,
  };

  /// 저장된 값에서 복원한다. 형태가 어긋나면 `null`.
  ///
  /// 로그인 정보가 깨졌다고 앱이 뜨지 않으면 안 되므로, 복원에 실패하면
  /// 로그아웃 상태로 시작한다.
  static AppUser? tryParse(Map<String, Object?> json) {
    final id = json['id'];
    final nickname = json['nickname'];
    final provider = AuthProvider.fromName(json['provider'] as String?);
    if (id is! String || nickname is! String || provider == null) return null;

    return AppUser(
      id: id,
      nickname: nickname,
      profileImageUrl: json['profileImageUrl'] as String?,
      provider: provider,
    );
  }
}
