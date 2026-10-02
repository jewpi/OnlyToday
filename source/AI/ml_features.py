'''학습과 실시간 추천이 함께 사용하는 모델 입력 Feature 정의.'''

from datetime import date

FEATURE_NAMES = (
    'category',
    'source',
    'today_type',
    'weather_type',
    'weather_last_chance',
    'weather_adverse',
    'weather_penalty',
    'explicit_interest_match',
    'behavior_preference',
    'distance_km',
    'days_until_end',
    'hour',
)


def build_feature_row(
    *,
    category: str,
    source: str,
    today_type: str,
    weather_type: str,
    explicit_interest_match: bool,
    behavior_preference: float,
    distance_km: float,
    end_date: str,
    reference_date: date,
    hour: int,
    weather_last_chance: bool = False,
    weather_adverse: bool = False,
    weather_penalty: float = 0.0,
) -> dict[str, str | float]:
    days_until_end = max(0, (date.fromisoformat(end_date) - reference_date).days)
    return {
        'category': category,
        'source': source,
        'today_type': today_type,
        'weather_type': weather_type,
        'weather_last_chance': float(weather_last_chance),
        'weather_adverse': float(weather_adverse),
        'weather_penalty': float(weather_penalty),
        'explicit_interest_match': float(explicit_interest_match),
        'behavior_preference': float(behavior_preference),
        'distance_km': float(distance_km),
        'days_until_end': float(days_until_end),
        'hour': float(hour),
    }
