"""환경변수 로딩. 모든 모듈은 여기서 키를 가져다 쓴다 (os.getenv 직접 호출 금지)."""
import os
from datetime import date, datetime
from zoneinfo import ZoneInfo

from dotenv import load_dotenv

load_dotenv()  # 프로젝트 루트의 .env 파일 로드

TOUR_API_KEY = os.getenv("TOUR_API_KEY", "")
KOPIS_API_KEY = os.getenv("KOPIS_API_KEY", "")
KAKAO_REST_API_KEY = os.getenv("KAKAO_REST_API_KEY", "")
OPENWEATHER_API_KEY = os.getenv("OPENWEATHER_API_KEY", "")
KASI_API_KEY = os.getenv("KASI_API_KEY", "")
DB_PATH = os.getenv("DB_PATH", "db/onlytoday.db")
CULTURE_EXHIBIT_API_KEY = os.getenv("CULTURE_EXHIBIT_API_KEY", "")

# 서버(EC2)는 UTC 로 동작한다. date.today() 를 그대로 쓰면 KST 09:00 이전에
# '어제'가 오늘로 잡힌다. 날짜가 곧 서비스 로직인 앱이라 반드시 KST 로 본다.
KST = ZoneInfo("Asia/Seoul")

# 날씨 판정 배치가 내다보는 일수. OpenWeather 5일 예보의 실질 한계가 4일이라
# 여기서 더 늘려도 예보가 없다. 서빙 API 의 MAYBE_HORIZON_DAYS(3) 와는 별개로,
# 배치는 조금 넓게 계산해두고 서빙이 좁혀 쓴다.
WEATHER_BATCH_HORIZON_DAYS = 4


def today_kst() -> date:
    """오늘(KST). date.today() 대신 항상 이걸 쓴다."""
    return datetime.now(KST).date()


def check_keys() -> None:
    """등록된 키 현황을 출력. 파이프라인 시작 시 호출해 빠진 키를 빨리 발견한다."""
    keys = {
        "TOUR_API_KEY": TOUR_API_KEY,
        "KOPIS_API_KEY": KOPIS_API_KEY,
        "KAKAO_REST_API_KEY": KAKAO_REST_API_KEY,
        "OPENWEATHER_API_KEY": OPENWEATHER_API_KEY,
        "KASI_API_KEY": KASI_API_KEY,
        "CULTURE_EXHIBIT_API_KEY": CULTURE_EXHIBIT_API_KEY,
        }
    
    for name, value in keys.items():
        status = "OK" if value else "비어있음 (.env 확인)"
        print(f"  {name}: {status}")


if __name__ == "__main__":
    check_keys()
