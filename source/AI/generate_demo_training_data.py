'''실제 Event DB를 사용해 재현 가능한 가상 추천 노출·반응 데이터를 만든다.'''

import argparse
import csv
import json
import math
import random
import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path

from ml_features import FEATURE_NAMES, build_feature_row

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DB_PATH = BASE_DIR.parent / 'data' / 'db' / 'onlytoday.db'
DEFAULT_OUTPUT_PATH = BASE_DIR / 'data' / 'demo_training_data.csv'
KST = timezone(timedelta(hours=9))
CITIES = (
    (37.5665, 126.9780),
    (35.1796, 129.0756),
    (35.1595, 126.8526),
    (36.3504, 127.3845),
    (35.8714, 128.6014),
)


def calculate_distance(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    radius = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dlat = p2 - p1
    dlon = math.radians(lon2) - math.radians(lon1)
    a = math.sin(dlat / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dlon / 2) ** 2
    return radius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def sigmoid(value: float) -> float:
    return 1 / (1 + math.exp(-value))


def load_events(db_path: Path) -> list[dict]:
    query = '''
        SELECT event_id, category, source, lat, lng, payload
        FROM events
        WHERE end_date >= date('now')
    '''
    with sqlite3.connect(str(db_path)) as connection:
        connection.row_factory = sqlite3.Row
        return [dict(row) for row in connection.execute(query)]


def get_weather_type(event: dict) -> str:
    try:
        payload = json.loads(event['payload'])
    except (json.JSONDecodeError, TypeError):
        payload = {}
    outdoor = payload.get('is_outdoor')
    if outdoor is True:
        return 'outdoor'
    if outdoor is False:
        return 'indoor'
    if event['category'] in {'축제', '관광지', '스포츠', '대학축제'}:
        return 'outdoor'
    return 'unknown'


def engagement_probability(features: dict, rng: random.Random) -> float:
    closeness = math.exp(-float(features['distance_km']) / 80)
    value = (
        -2.2
        + 1.4 * float(features['explicit_interest_match'])
        + 2.2 * float(features['behavior_preference'])
        + 1.2 * float(features['today_type'] == 'today_last')
        + 0.5 * float(features['today_type'] == 'today_start')
        + 0.55 * float(features.get('weather_last_chance', 0.0))
        - 1.10 * float(features.get('weather_adverse', 0.0))
        + 1.2 * closeness
        + 0.2 * float(17 <= float(features['hour']) <= 21)
        + rng.gauss(0, 0.35)
    )
    return sigmoid(value)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--samples', type=int, default=3000)
    parser.add_argument('--seed', type=int, default=42)
    parser.add_argument('--db-path', type=Path, default=DEFAULT_DB_PATH)
    parser.add_argument('--output', type=Path, default=DEFAULT_OUTPUT_PATH)
    args = parser.parse_args()

    rng = random.Random(args.seed)
    events = load_events(args.db_path)
    if not events:
        raise RuntimeError('학습 데이터 생성에 사용할 이벤트가 없습니다.')
    categories = sorted({event['category'] for event in events})
    now = datetime.now(KST)
    start = now - timedelta(days=60)
    rows = []

    for index in range(args.samples):
        event = rng.choice(events)
        user_id = rng.randint(1, 60)
        category = event['category']
        favorite = categories[(user_id - 1) % len(categories)]
        disliked = categories[(user_id + 2) % len(categories)]

        if category == favorite:
            preference = rng.uniform(0.65, 1.0)
        elif category == disliked:
            preference = rng.uniform(-1.0, -0.55)
        else:
            preference = rng.uniform(-0.15, 0.2)
        interest_match = category == favorite and rng.random() < 0.8

        base_lat, base_lng = CITIES[(user_id - 1) % len(CITIES)]
        user_lat = base_lat + rng.uniform(-0.08, 0.08)
        user_lng = base_lng + rng.uniform(-0.08, 0.08)
        distance = calculate_distance(user_lat, user_lng, event['lat'], event['lng'])

        roll = rng.random()
        if roll < 0.25:
            today_type, days_until_end = 'today_last', 0
        elif roll < 0.45:
            today_type, days_until_end = 'today_start', rng.randint(1, 21)
        else:
            today_type, days_until_end = 'active', rng.randint(1, 30)
        hour = rng.randint(9, 22)
        reference_date = now.date()
        end_date = (reference_date + timedelta(days=days_until_end)).isoformat()

        event_weather_type = get_weather_type(event)
        weather_adverse = event_weather_type == 'outdoor' and rng.random() < 0.22
        weather_penalty = rng.choice((10, 12, 16)) if weather_adverse else 0
        features = build_feature_row(
            category=category,
            source=event['source'],
            today_type=today_type,
            weather_type=event_weather_type,
            explicit_interest_match=interest_match,
            behavior_preference=preference,
            distance_km=distance,
            end_date=end_date,
            reference_date=reference_date,
            hour=hour,
            weather_last_chance=(
                today_type == 'today_last'
                and event_weather_type == 'outdoor'
                and not weather_adverse
            ),
            weather_adverse=weather_adverse,
            weather_penalty=weather_penalty,
        )
        probability = engagement_probability(features, rng)
        label = int(rng.random() < probability)
        progress = index / max(1, args.samples - 1)
        shown_at = start + timedelta(seconds=progress * 60 * 86400)
        rows.append(
            {
                'request_id': f'synthetic-{index + 1:05d}',
                'user_id': user_id,
                'event_id': event['event_id'],
                'shown_at': shown_at.isoformat(),
                'synthetic': 1,
                **features,
                'label': label,
            }
        )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        'request_id', 'user_id', 'event_id', 'shown_at', 'synthetic',
        *FEATURE_NAMES, 'label',
    ]
    with args.output.open('w', encoding='utf-8', newline='') as file:
        writer = csv.DictWriter(file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    positives = sum(row['label'] for row in rows)
    print(f'가상 학습 데이터: {len(rows)}건')
    print(f'긍정 반응: {positives}건 ({positives / len(rows):.1%})')
    print(f'저장 위치: {args.output}')


if __name__ == '__main__':
    main()
