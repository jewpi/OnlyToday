'''Verification of social-provider credentials received from the mobile app.'''
import json
from dataclasses import dataclass
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from google.auth.transport.requests import Request as GoogleRequest
from google.auth.exceptions import TransportError
from google.oauth2 import id_token as google_id_token

import config


class SocialAuthError(Exception):
    pass


class SocialAuthConfigurationError(SocialAuthError):
    pass


class SocialAuthProviderUnavailableError(SocialAuthError):
    pass


@dataclass(frozen=True)
class VerifiedSocialIdentity:
    provider: str
    subject: str
    nickname: str
    profile_image_url: str | None = None


def configured_providers() -> list[str]:
    providers: list[str] = []
    if config.GOOGLE_WEB_CLIENT_ID:
        providers.append('google')
    if config.KAKAO_APP_ID:
        providers.append('kakao')
    return providers


def verify_social_credential(provider: str, credential: str) -> VerifiedSocialIdentity:
    if provider == 'google':
        return _verify_google(credential)
    if provider == 'kakao':
        return _verify_kakao(credential)
    raise SocialAuthError('지원하지 않는 로그인 제공자입니다.')


def _verify_google(credential: str) -> VerifiedSocialIdentity:
    if not config.GOOGLE_WEB_CLIENT_ID:
        raise SocialAuthConfigurationError('Google 서버 로그인이 설정되지 않았습니다.')
    try:
        payload = google_id_token.verify_oauth2_token(
            credential,
            GoogleRequest(),
            config.GOOGLE_WEB_CLIENT_ID,
        )
    except (ValueError, TypeError) as exc:
        raise SocialAuthError('유효하지 않은 Google 로그인입니다.') from exc
    except TransportError as exc:
        raise SocialAuthProviderUnavailableError(
            'Google 로그인 서버에 연결할 수 없습니다.'
        ) from exc
    subject = str(payload.get('sub') or '').strip()
    if not subject:
        raise SocialAuthError('Google 사용자 식별자가 없습니다.')
    nickname = str(payload.get('name') or '').strip()
    if not nickname:
        email = str(payload.get('email') or '').strip()
        nickname = email.split('@', 1)[0] if email else 'Google 사용자'
    picture = str(payload.get('picture') or '').strip() or None
    return VerifiedSocialIdentity('google', subject, nickname, picture)


def _verify_kakao(credential: str) -> VerifiedSocialIdentity:
    if not config.KAKAO_APP_ID:
        raise SocialAuthConfigurationError('Kakao 서버 로그인이 설정되지 않았습니다.')
    token_info = _kakao_get(
        'https://kapi.kakao.com/v1/user/access_token_info',
        credential,
    )
    app_id = str(token_info.get('app_id') or '')
    if app_id != config.KAKAO_APP_ID:
        raise SocialAuthError('다른 Kakao 앱에서 발급된 로그인입니다.')
    subject = str(token_info.get('id') or '').strip()
    if not subject:
        raise SocialAuthError('Kakao 사용자 식별자가 없습니다.')

    profile_data = _kakao_get('https://kapi.kakao.com/v2/user/me', credential)
    account = profile_data.get('kakao_account') or {}
    profile = account.get('profile') or {}
    nickname = str(profile.get('nickname') or '').strip() or '카카오 사용자'
    picture = str(
        profile.get('profile_image_url') or profile.get('thumbnail_image_url') or ''
    ).strip() or None
    return VerifiedSocialIdentity('kakao', subject, nickname, picture)


def _kakao_get(url: str, credential: str) -> dict:
    request = Request(
        url,
        headers={'Authorization': f'Bearer {credential}'},
        method='GET',
    )
    try:
        with urlopen(request, timeout=config.SOCIAL_AUTH_TIMEOUT_SECONDS) as response:
            body = json.loads(response.read().decode('utf-8'))
    except HTTPError as exc:
        raise SocialAuthError('유효하지 않은 Kakao 로그인입니다.') from exc
    except (URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise SocialAuthProviderUnavailableError(
            'Kakao 로그인 서버에 연결할 수 없습니다.'
        ) from exc
    if not isinstance(body, dict):
        raise SocialAuthError('Kakao 로그인 응답 형식이 올바르지 않습니다.')
    return body
