'''API configuration loaded from environment variables.'''
import os
from datetime import timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

try:
    KST = ZoneInfo('Asia/Seoul')
except ZoneInfoNotFoundError:
    KST = timezone(timedelta(hours=9), name='KST')

DB_PATH = os.getenv('DB_PATH', '/data/onlytoday.db')
INTERACTION_DB_PATH = os.getenv('INTERACTION_DB_PATH', '/state/interactions.db')
RECOMMENDER_MODEL_PATH = os.getenv(
    'RECOMMENDER_MODEL_PATH',
    str(Path(__file__).resolve().parent / 'models' / 'recommender.joblib'),
)
LAMBDAMART_MODEL_PATH = os.getenv(
    'LAMBDAMART_MODEL_PATH',
    str(Path(__file__).resolve().parent / 'models' / 'lambdamart.joblib'),
)

DEFAULT_LAT = float(os.getenv('DEFAULT_LAT', '37.5665'))
DEFAULT_LNG = float(os.getenv('DEFAULT_LNG', '126.9780'))
MAYBE_HORIZON_DAYS = int(os.getenv('MAYBE_HORIZON_DAYS', '3'))
INTERACTION_RETENTION_DAYS = int(os.getenv('INTERACTION_RETENTION_DAYS', '180'))
AUTH_SESSION_DAYS = int(os.getenv('AUTH_SESSION_DAYS', '30'))
SOCIAL_AUTH_TIMEOUT_SECONDS = float(os.getenv('SOCIAL_AUTH_TIMEOUT_SECONDS', '5'))

# 공개 OAuth 클라이언트 식별자다. 비밀키는 저장소나 앱에 넣지 않는다.
GOOGLE_WEB_CLIENT_ID = os.getenv('GOOGLE_WEB_CLIENT_ID', '').strip()
# Kakao 액세스 토큰 정보의 app_id와 비교할 숫자형 앱 ID.
KAKAO_APP_ID = os.getenv('KAKAO_APP_ID', '').strip()

# 콘텐츠별 생성 포스터는 API 요청 중 만들지 않고 별도 작업자가 /state에 저장한다.
# GEMINI_API_KEY fallback keeps existing local .env files working during migration.
GMS_API_KEY = (os.getenv('GMS_API_KEY') or os.getenv('GEMINI_API_KEY', '')).strip()
GMS_GEMINI_BASE_URL = os.getenv(
    'GMS_GEMINI_BASE_URL',
    'https://gms.ssafy.io/gmsapi/generativelanguage.googleapis.com',
).rstrip('/')
GMS_IMAGE_MODEL = os.getenv('GMS_IMAGE_MODEL', 'gemini-2.5-flash-image').strip()
POSTER_IMAGE_DIR = os.getenv('POSTER_IMAGE_DIR', '/state/posters')
PUBLIC_BASE_URL = os.getenv('PUBLIC_BASE_URL', 'https://oneulman.duckdns.org').rstrip('/')
POSTER_MAX_PER_DAY = max(0, int(os.getenv('POSTER_MAX_PER_DAY', '10')))
POSTER_MAX_PER_RUN = max(0, int(os.getenv('POSTER_MAX_PER_RUN', '5')))
POSTER_WORKER_INTERVAL_SECONDS = max(60, int(os.getenv('POSTER_WORKER_INTERVAL_SECONDS', '21600')))

# 콘텐츠별 한 줄 소개(추천 이유 앞부분). 요청 중 생성하지 않고 워커가 미리 만든다.
GMS_TEXT_MODEL = os.getenv('GMS_TEXT_MODEL', 'gemini-2.5-flash').strip()
BLURB_MAX_PER_DAY = max(0, int(os.getenv('BLURB_MAX_PER_DAY', '300')))
BLURB_MAX_PER_RUN = max(0, int(os.getenv('BLURB_MAX_PER_RUN', '120')))
BLURB_WORKER_INTERVAL_SECONDS = max(60, int(os.getenv('BLURB_WORKER_INTERVAL_SECONDS', '3600')))
# 워커가 KOPIS 상세(출연·러닝타임·가격)를 직접 보강할 때 쓴다. 없으면 payload만 사용.
KOPIS_API_KEY = os.getenv('KOPIS_API_KEY', '').strip()
