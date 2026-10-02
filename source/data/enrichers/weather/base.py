"""
날씨 Provider 인터페이스.

파이프라인의 나머지 부분은 이 인터페이스만 알고, 실제 소스(OpenWeather냐
기상청이냐)는 모른다. 나중에 기상청으로 교체하거나 병행해도 여기만 갈아끼우면 됨.
→ 자소서 포인트: "API 특성 비교 후 Provider 추상화로 교체 가능성을 설계"
"""
from abc import ABC, abstractmethod
from datetime import date

from pydantic import BaseModel


class DailyWeather(BaseModel):
    """표준화된 하루치 날씨. '오늘만?' 판단에 필요한 최소 정보만."""
    target_date: date
    rain_expected: bool          # 강수 여부 (확률 임계값은 provider가 판단)
    rain_probability: float      # 0.0 ~ 1.0
    temp_min: float
    temp_max: float
    summary: str                 # "맑음", "흐리고 비" 등


class WeatherProvider(ABC):
    @abstractmethod
    def get_forecast(self, lat: float, lng: float, target: date) -> DailyWeather:
        """특정 좌표/날짜의 예보를 표준 형태로 반환."""
        ...
