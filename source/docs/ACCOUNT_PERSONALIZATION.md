# 계정 기반 개인화

카카오·Google 로그인 성공 후 앱이 제공자 인증 정보를 `POST /api/v1/auth/social`로
보낸다. 서버는 클라이언트가 보낸 사용자 ID를 믿지 않고 제공자에게 인증 정보를
검증한 뒤 내부 `user-...` ID와 무작위 세션 토큰을 발급한다.

## 서버 환경변수

- `GOOGLE_WEB_CLIENT_ID`: Android 앱의 `serverClientId`와 같은 웹 OAuth 클라이언트 ID
- `KAKAO_APP_ID`: Kakao Developers 앱 화면의 숫자형 앱 ID
- `AUTH_SESSION_DAYS`: 오늘만 세션 유효기간, 기본 30일

키 값이 없는 제공자는 헬스 응답의 `accountAuthProviders`에서 제외되며 해당
로그인은 503으로 거절된다. 값은 GitLab CI/CD 변수 또는 서버 `.env`로 주입하고
저장소에 커밋하지 않는다.

## API 흐름

1. 앱이 소셜 SDK로 로그인하고 Google ID 토큰 또는 Kakao 액세스 토큰을 받는다.
2. `anonymousUserId`와 함께 `/api/v1/auth/social`로 전송한다.
3. 서버가 토큰을 검증하고 `users`, `social_accounts`, `auth_sessions`를 갱신한다.
4. 해당 기기의 기존 익명 행동을 내부 사용자 ID로 한 번 이전한다.
5. 앱은 반환된 토큰을 보안 저장소에 넣고 이후 요청에
   `Authorization: Bearer ...`를 붙인다.
6. 로그인 직후 로컬에서 추가·해제한 찜을 `/api/v1/favorites/sync`로 보내고,
   서버가 반환한 계정 찜 목록으로 기기 캐시를 갱신한다.

추천·행동 API는 유효한 세션이 있으면 요청 본문의 `userId`를 무시하고 세션의
내부 사용자 ID를 사용한다. 비회원 호환을 위해 `device-...` 형식의 익명 ID만
인증 없이 허용한다.

## 계정 찜 동기화

- `GET /api/v1/favorites`: 현재 계정의 찜 목록 조회
- `POST /api/v1/favorites`: 찜 한 건 저장 또는 최신 스냅샷으로 갱신
- `DELETE /api/v1/favorites/{contentId}`: 찜 한 건 해제
- `POST /api/v1/favorites/sync`: 기기의 추가·삭제 대기 항목을 원자적으로 병합

찜 목록은 서비스 상태 DB의 `account_favorites`에 계정별로 저장한다. 앱은 빠른
화면 표시를 위해 로컬 캐시도 유지하지만, 로그인 상태에서는 서버 목록을 최종
기준으로 사용한다. 오프라인 해제 항목은 `favorite_removed_ids`, 아직 서버에
반영하지 못한 추가 항목은 `favorite_added_ids`에 보관해 다음 동기화에서
재시도한다. 따라서 다른 기기의 오래된 전체 캐시가 이미 해제한 찜을 다시
추가하지 않는다.

로그아웃할 때는 마지막 변경을 먼저 서버에 동기화한 뒤 기기의 계정 세션과 로컬
캐시만 지운다. 서버의 계정 찜은 유지되어 다음 로그인에서 복원된다.

## 확인

```bash
curl https://oneulman.duckdns.org/api/v1/health
```

`accountStoreReachable`이 `true`이고 사용할 제공자가 `accountAuthProviders`에
있어야 한다. 실제 토큰은 로그나 문서에 남기지 않는다.
