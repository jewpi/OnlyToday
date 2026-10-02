"""OpenWeather 기반 WeatherProvider 구현. 좌표를 반올림해 호출을 절약한다."""
from collections import defaultdict
from datetime import date, datetime, timezone
from functools import lru_cache

import requests

import config
from enrichers.weather.base import WeatherProvider, DailyWeather

URL = "https://api.openweathermap.org/data/2.5/forecast"


class OpenWeatherProvider(WeatherProvider):
    def get_forecast(self, lat: float, lng: float, target: date) -> DailyWeather | None:
        """target 날짜의 예보. 예보 범위(5일) 밖이면 None."""
        daily = _fetch_5day(round(lat, 1), round(lng, 1))  # 0.1도≈11km 반올림 → 캐시 효율
        return daily.get(target.isoformat())


@lru_cache(maxsize=2048)
def _fetch_5day(lat: float, lng: float) -> dict:
    resp = requests.get(URL, params={
        "lat": lat, "lon": lng, "appid": config.OPENWEATHER_API_KEY,
        "units": "metric", "lang": "kr",
    }, timeout=10)
    resp.raise_for_status()

    body = resp.json()
    # dt_txt는 UTC 날짜다. 한국 00~09시 예보는 UTC로 전날에 해당하므로
    # 현지 날짜로 묶지 않으면 오늘/내일 날씨 판정이 뒤바뀐다.
    local_offset = int(body.get("city", {}).get("timezone", 0))
    buckets = defaultdict(lambda: {"temps": [], "pops": [], "rain": False, "desc": set()})
    for item in body["list"]:
        day = datetime.fromtimestamp(
            int(item["dt"]) + local_offset, tz=timezone.utc
        ).date().isoformat()
        b = buckets[day]
        b["temps"].append(item["main"]["temp"])
        b["pops"].append(item.get("pop", 0.0))
        b["desc"].add(item["weather"][0]["description"])
        if item["weather"][0]["main"] in ("Rain", "Snow", "Thunderstorm"):
            b["rain"] = True

    return {
        day: DailyWeather(
            target_date=date.fromisoformat(day),
            rain_expected=b["rain"] or max(b["pops"]) >= 0.6,
            rain_probability=max(b["pops"]),
            temp_min=min(b["temps"]), temp_max=max(b["temps"]),
            summary=", ".join(sorted(b["desc"])[:2]),
        )
        for day, b in buckets.items()
    }
