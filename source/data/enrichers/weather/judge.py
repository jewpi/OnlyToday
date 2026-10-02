"""'오늘만?' 판정 — 관람 가능일 캘린더 방식. 판정 근거를 문자열로 함께 반환."""
from datetime import date, timedelta

import config
from enrichers.weather.base import WeatherProvider

# 카테고리 기반 야외 판정. 스포츠(야구·축구 홈경기)는 manual 소스로 수집 중,
# 대학축제는 뉴스 감지 수집기 도입 예정 — 카테고리가 들어오면 그대로 판정 대상이 된다.
OUTDOOR_CATEGORIES = {"축제", "관광지", "스포츠", "대학축제"}
HEATWAVE_TEMP_C = 35.0


def is_outdoor(category: str, payload: dict | None = None) -> bool:
    """콘텐츠의 명시적 야외 여부를 우선하고 카테고리를 보조로 사용한다."""
    explicit = (payload or {}).get("is_outdoor")
    if isinstance(explicit, bool):
        return explicit
    return category in OUTDOOR_CATEGORIES


def judge_today_adverse(weather) -> tuple[bool, bool, bool, str | None]:
    """오늘 비 또는 35도 이상 폭염인지 구조화된 값으로 반환한다."""
    rain = bool(weather.rain_expected)
    heatwave = weather.temp_max >= HEATWAVE_TEMP_C
    if not (rain or heatwave):
        return False, rain, heatwave, None

    reasons = []
    if rain:
        reasons.append(f"비 예보(강수확률 {weather.rain_probability:.0%})")
    if heatwave:
        reasons.append(f"폭염 예보(최고 {weather.temp_max:.1f}°C)")
    return True, rain, heatwave, ", ".join(reasons)


def judge_last_chance(category: str, lat: float, lng: float,
                      end_date: date, provider: WeatherProvider,
                      today: date | None = None,
                      outdoor: bool | None = None) -> tuple[bool, str]:
    """
    (오늘이 실질 마지막인가, 근거) 반환. 야외 행사만 판정.

    today 를 인자로 받는 이유: 배치가 '오늘' 을 한 번 정해 전 이벤트에 같은
    기준을 적용해야 한다. 함수 안에서 매번 날짜를 읽으면 자정 근처에 실행된
    배치가 이벤트마다 다른 기준으로 판정할 수 있다.
    기본값은 KST — 서버가 UTC 라 date.today() 를 쓰면 하루가 밀린다.
    """
    today = today or config.today_kst()
    if not (is_outdoor(category) if outdoor is None else outdoor):
        return False, "실내 행사 — 날씨 무관"
    if end_date <= today:
        return False, "이미 오늘이 공식 마지막(오늘만! 대상)"

    # 오늘~종료일(예보 한계까지)의 관람 가능 여부 판정
    horizon = min(end_date, today + timedelta(days=config.WEATHER_BATCH_HORIZON_DAYS))
    viewable = []
    missing = 0
    day = today
    while day <= horizon:
        w = provider.get_forecast(lat, lng, day)
        if w is None:
            missing += 1
            viewable.append((day, True, "예보 범위 밖 — 가능으로 간주"))
        else:
            ok = not w.rain_expected and w.temp_max < 35 and w.temp_min > -12
            reason = w.summary + (f", 강수확률 {w.rain_probability:.0%}" if w.rain_expected else "")
            viewable.append((day, ok, reason))
        day += timedelta(days=1)

    # 예보를 하나도 못 받았다면 '날씨가 좋다' 가 아니라 '판정을 못 했다'.
    # 이 둘을 구분하지 않으면 API 쿼터 소진·키 만료가 "승격 0건" 으로 위장되고,
    # 섹션이 조용히 영구히 비어 있게 된다.
    if missing == len(viewable):
        return False, "예보 없음 — 판정 불가"

    ok_days = [d for d, ok, _ in viewable if ok]
    if ok_days == [today]:
        bad = [f"{d.strftime('%m/%d')} {r}" for d, ok, r in viewable if not ok]
        return True, f"내일부터 관람 불가 예보 ({'; '.join(bad[:2])})"
    return False, "남은 기간 중 관람 가능일 존재"
