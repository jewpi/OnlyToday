import csv
import html
import json
import math
import os
import sqlite3
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any

import joblib
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from ml_features import build_feature_row

app = FastAPI(title='오늘만 AI 추천 API', version='0.3.0')
BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DB_PATH = BASE_DIR.parent / 'data' / 'db' / 'onlytoday.db'
DB_PATH = Path(os.getenv('ONLYTODAY_DB_PATH', str(DEFAULT_DB_PATH)))
BEHAVIOR_PATH = Path(
    os.getenv('USER_BEHAVIOR_PATH', str(BASE_DIR / 'data' / 'demo_user_behaviors.csv'))
)
MODEL_PATH = Path(
    os.getenv('RECOMMENDER_MODEL_PATH', str(BASE_DIR / 'models' / 'recommender.joblib'))
)
SERVICE_TIMEZONE = timezone(timedelta(hours=9))
RULE_SCORE_WEIGHT = 0.6
ML_SCORE_WEIGHT = 0.4
_MODEL_CACHE: dict[str, Any] | None = None
_MODEL_MODIFIED_AT: float | None = None

ACTION_WEIGHTS = {
    'IMPRESSION': 0,
    'CLICK': 1,
    'DETAIL_VIEW': 2,
    'LIKE': 4,
    'SHARE': 4,
    'DISLIKE': -5,
}
BEHAVIOR_HALF_LIFE_DAYS = 30

TODAY_TYPE_LABELS = {'today_last': '오늘만!', 'today_start': '오늘부터!'}
INTEREST_CATEGORY_MAP = {
    'popup': '팝업스토어', '팝업': '팝업스토어', 'exhibition': '전시',
    'performance': '공연', 'festival': '축제', 'sports': '스포츠',
    'esports': 'e스포츠', 'nature': '천문', 'astronomy': '천문',
    'movie': '영화', 'tour': '관광지', 'attraction': '관광지',
    'university_festival': '대학축제', 'culture': '문화시설',
}


class RecommendRequest(BaseModel):
    user_id: int
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    interests: list[str] = Field(default_factory=list)
    max_distance_km: float | None = Field(default=None, gt=0, le=500)
    top_n: int = Field(default=5, ge=1, le=50)


def service_today() -> date:
    return datetime.now(SERVICE_TIMEZONE).date()


def calculate_distance(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    '''두 위경도 사이의 거리를 Haversine 공식으로 계산합니다(km).'''
    radius = 6371.0
    lat1_rad = math.radians(lat1)
    lon1_rad = math.radians(lon1)
    lat2_rad = math.radians(lat2)
    lon2_rad = math.radians(lon2)
    dlat = lat2_rad - lat1_rad
    dlon = lon2_rad - lon1_rad
    a = (
        math.sin(dlat / 2) ** 2
        + math.cos(lat1_rad)
        * math.cos(lat2_rad)
        * math.sin(dlon / 2) ** 2
    )
    a = min(1.0, max(0.0, a))
    c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return radius * c


def distance_score(distance_km: float) -> int:
    if distance_km <= 2:
        return 15
    if distance_km <= 5:
        return 10
    if distance_km <= 10:
        return 5
    return 0


def today_score(today_type: str) -> int:
    return 25 if today_type == 'today_last' else 15


def normalize_interests(interests: list[str]) -> set[str]:
    normalized = set()
    for interest in interests:
        value = interest.strip()
        if value:
            normalized.add(
                INTEREST_CATEGORY_MAP.get(value.casefold(), value).casefold()
            )
    return normalized


def make_reason(
    today_type: str,
    interest_matched: bool,
    behavior_preference: float,
    distance_km: float,
) -> str:
    first = (
        '오늘이 마지막 날입니다'
        if today_type == 'today_last'
        else '오늘 시작하는 콘텐츠입니다'
    )
    reasons = [first]
    if interest_matched:
        reasons.append('관심 분야와 일치합니다')
    if behavior_preference > 0.2:
        reasons.append('과거 행동에서 선호한 분야입니다')
    if distance_km <= 2:
        reasons.append('현재 위치에서 매우 가깝습니다')
    elif distance_km <= 5:
        reasons.append('현재 위치에서 가까운 편입니다')
    elif distance_km <= 10:
        reasons.append('10km 안에서 방문할 수 있습니다')
    return '. '.join(reasons) + '.'


def parse_payload(payload_text: str | None) -> dict[str, Any]:
    if not payload_text:
        return {}
    try:
        payload = json.loads(payload_text)
    except (json.JSONDecodeError, TypeError):
        return {}
    return payload if isinstance(payload, dict) else {}


def get_model_bundle() -> dict[str, Any] | None:
    global _MODEL_CACHE, _MODEL_MODIFIED_AT
    if not MODEL_PATH.is_file():
        return None
    modified_at = MODEL_PATH.stat().st_mtime
    if _MODEL_CACHE is not None and _MODEL_MODIFIED_AT == modified_at:
        return _MODEL_CACHE
    try:
        bundle = joblib.load(MODEL_PATH)
    except Exception:
        return None
    if not isinstance(bundle, dict) or 'model' not in bundle:
        return None
    _MODEL_CACHE = bundle
    _MODEL_MODIFIED_AT = modified_at
    return bundle


def predict_engagement(features: dict) -> tuple[float, str] | None:
    bundle = get_model_bundle()
    if bundle is None:
        return None
    try:
        probability = float(bundle['model'].predict_proba([features])[0][1])
    except Exception:
        return None
    return probability, str(bundle.get('model_version', 'unknown'))


def load_event_category_map(event_ids: set[str]) -> dict[str, str]:
    if not event_ids:
        return {}
    placeholders = ','.join('?' for _ in event_ids)
    query = f'SELECT event_id, category FROM events WHERE event_id IN ({placeholders})'
    try:
        with sqlite3.connect(str(DB_PATH)) as connection:
            connection.execute('PRAGMA query_only = ON')
            rows = connection.execute(query, tuple(event_ids)).fetchall()
    except sqlite3.Error as error:
        raise HTTPException(
            status_code=500,
            detail='행동 데이터의 이벤트 정보를 읽을 수 없습니다.',
        ) from error
    return {event_id: category for event_id, category in rows}


def load_user_behavior_profile(user_id: int) -> tuple[dict[str, float], int]:
    if not BEHAVIOR_PATH.is_file():
        return {}, 0

    records = []
    with BEHAVIOR_PATH.open(encoding='utf-8-sig', newline='') as file:
        for row in csv.DictReader(file):
            try:
                row_user_id = int(row['user_id'])
            except (KeyError, TypeError, ValueError):
                continue
            action = row.get('action', '').strip().upper()
            if row_user_id == user_id and action in ACTION_WEIGHTS:
                records.append(row)

    category_map = load_event_category_map(
        {row['event_id'] for row in records if row.get('event_id')}
    )
    now = datetime.now(SERVICE_TIMEZONE)
    raw_scores: dict[str, float] = {}

    for row in records:
        category = category_map.get(row.get('event_id', ''))
        if not category:
            continue
        try:
            occurred_at = datetime.fromisoformat(row['timestamp'])
        except (KeyError, TypeError, ValueError):
            continue
        if occurred_at.tzinfo is None:
            occurred_at = occurred_at.replace(tzinfo=SERVICE_TIMEZONE)
        age_days = max(0.0, (now - occurred_at).total_seconds() / 86400)
        recency = 0.5 ** (age_days / BEHAVIOR_HALF_LIFE_DAYS)
        raw_scores[category] = raw_scores.get(category, 0.0) + (
            ACTION_WEIGHTS[row['action'].strip().upper()] * recency
        )

    scale = max((abs(value) for value in raw_scores.values()), default=0.0)
    if scale == 0:
        return {}, len(records)
    profile = {category: round(value / scale, 4) for category, value in raw_scores.items()}
    return profile, len(records)


def load_today_events(target_date: date | None = None) -> list[dict[str, Any]]:
    '''demo.py와 같은 기준으로 오늘 종료/시작 콘텐츠를 조회합니다.'''
    if not DB_PATH.is_file():
        raise HTTPException(status_code=500, detail='onlytoday.db를 찾을 수 없습니다.')

    today_value = (target_date or service_today()).isoformat()
    query = '''
        SELECT
            event_id, title, category, start_date, end_date,
            lat, lng, source, source_url, payload,
            CASE
                WHEN end_date = :today THEN 'today_last'
                WHEN start_date = :today AND end_date > :today THEN 'today_start'
            END AS today_type
        FROM events
        WHERE (
            (
                end_date = :today
                AND (
                    json_extract(payload, '$.booking_info') IS NULL
                    OR json_extract(payload, '$.booking_info') != '공연완료'
                )
            )
            OR (start_date = :today AND end_date > :today)
        )
        ORDER BY
            CASE WHEN end_date = :today THEN 0 ELSE 1 END,
            category,
            title
    '''

    try:
        with sqlite3.connect(str(DB_PATH)) as connection:
            connection.row_factory = sqlite3.Row
            connection.execute('PRAGMA query_only = ON')
            rows = connection.execute(query, {'today': today_value}).fetchall()
    except sqlite3.Error as error:
        raise HTTPException(
            status_code=500,
            detail='추천 데이터베이스를 읽을 수 없습니다.',
        ) from error
    return [dict(row) for row in rows]


def weather_type(payload: dict[str, Any], category: str) -> str:
    outdoor = payload.get('is_outdoor')
    if outdoor is True:
        return 'outdoor'
    if outdoor is False:
        return 'indoor'
    if category in {'축제', '관광지', '대학축제'}:
        return 'outdoor'
    return 'unknown'


@app.get('/')
def root():
    model_bundle = get_model_bundle()
    return {
        'message': '오늘만 AI Server',
        'version': app.version,
        'database_ready': DB_PATH.is_file(),
        'model_ready': model_bundle is not None,
        'model_version': model_bundle.get('model_version') if model_bundle else None,
    }


@app.post('/recommend')
def recommend(request: RecommendRequest):
    events = load_today_events()
    interests = normalize_interests(request.interests)
    behavior_profile, interaction_count = load_user_behavior_profile(request.user_id)
    reference_date = service_today()
    recommendation_hour = datetime.now(SERVICE_TIMEZONE).hour
    model_version = None
    ml_applied = False
    recommendations = []

    for event in events:
        distance_km = calculate_distance(
            request.latitude,
            request.longitude,
            float(event['lat']),
            float(event['lng']),
        )
        if request.max_distance_km is not None and distance_km > request.max_distance_km:
            continue

        category = str(event['category']).strip()
        interest_matched = category.casefold() in interests
        interest_points = 30 if interest_matched else 0
        behavior_preference = behavior_profile.get(category, 0.0)
        behavior_points = round(behavior_preference * 30)
        today_points = today_score(event['today_type'])
        proximity_points = distance_score(distance_km)
        rule_score = max(
            0,
            min(
                100,
                interest_points + behavior_points + today_points + proximity_points,
            ),
        )
        payload = parse_payload(event['payload'])
        event_weather_type = weather_type(payload, category)
        features = build_feature_row(
            category=category,
            source=event['source'],
            today_type=event['today_type'],
            weather_type=event_weather_type,
            explicit_interest_match=interest_matched,
            behavior_preference=behavior_preference,
            distance_km=distance_km,
            end_date=event['end_date'],
            reference_date=reference_date,
            hour=recommendation_hour,
        )
        prediction = predict_engagement(features) if behavior_profile else None
        ml_probability = prediction[0] if prediction else None
        if prediction:
            model_version = prediction[1]
            ml_applied = True
            score = round(
                rule_score * RULE_SCORE_WEIGHT
                + ml_probability * 100 * ML_SCORE_WEIGHT,
                1,
            )
        else:
            score = rule_score

        recommendations.append(
            {
                'event_id': event['event_id'],
                'content_id': event['event_id'],
                'title': html.unescape(str(event['title'])),
                'category': category,
                'today_type': event['today_type'],
                'today_label': TODAY_TYPE_LABELS[event['today_type']],
                'start_date': event['start_date'],
                'end_date': event['end_date'],
                'weather_type': event_weather_type,
                'distance_km': round(distance_km, 2),
                'today_score': score,
                'rule_score': rule_score,
                'ml_probability': (
                    round(ml_probability, 4) if ml_probability is not None else None
                ),
                'score_detail': {
                    'interest': interest_points,
                    'behavior': behavior_points,
                    'today': today_points,
                    'distance': proximity_points,
                },
                'reason': make_reason(
                    event['today_type'],
                    interest_matched,
                    behavior_preference,
                    distance_km,
                ),
                'source': event['source'],
                'source_url': event['source_url'],
                'image_url': payload.get('image_url'),
                'location_name': payload.get('location_name'),
            }
        )

    recommendations.sort(
        key=lambda item: (-item['today_score'], item['distance_km'], item['title'])
    )
    return {
        'user_id': request.user_id,
        'based_on': service_today().isoformat(),
        'candidate_count': len(recommendations),
        'personalization': {
            'mode': (
                'hybrid_ml'
                if ml_applied
                else ('behavior_hybrid' if behavior_profile else 'cold_start')
            ),
            'interaction_count': interaction_count,
            'category_preferences': behavior_profile,
            'model_version': model_version,
            'synthetic_training': True if ml_applied else None,
            'rule_weight': RULE_SCORE_WEIGHT if ml_applied else 1.0,
            'ml_weight': ML_SCORE_WEIGHT if ml_applied else 0.0,
        },
        'recommendations': recommendations[: request.top_n],
    }
