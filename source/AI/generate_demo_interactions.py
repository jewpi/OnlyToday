'''Generate realistic synthetic interaction funnels in the production DB shape.

The output is a separate SQLite file. It never opens the service interaction DB,
so demo training cannot pollute real account histories.
'''

import argparse
import json
import math
import random
import sqlite3
from collections import Counter
from datetime import datetime, timedelta, timezone
from pathlib import Path

from generate_demo_training_data import (
    CITIES,
    DEFAULT_DB_PATH,
    calculate_distance,
    get_weather_type,
)


BASE_DIR = Path(__file__).resolve().parent
DEFAULT_OUTPUT = BASE_DIR / 'data' / 'demo_interactions.db'
SECTIONS = ('onlyToday', 'fromToday', 'maybeToday')
SECTION_BASE = {'onlyToday': 80, 'fromToday': 62, 'maybeToday': 86}


def sigmoid(value: float) -> float:
    return 1.0 / (1.0 + math.exp(-max(-20.0, min(20.0, value))))


def load_candidates(event_db: Path) -> list[dict]:
    with sqlite3.connect(event_db) as conn:
        conn.row_factory = sqlite3.Row
        rows = conn.execute(
            '''SELECT event_id, category, source, lat, lng, payload
               FROM events
               WHERE end_date >= date('now')
                 AND lat IS NOT NULL AND lng IS NOT NULL'''
        ).fetchall()
    return [dict(row) for row in rows]


def create_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        '''
        PRAGMA journal_mode=WAL;
        CREATE TABLE user_interactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            content_id TEXT NOT NULL,
            action TEXT NOT NULL,
            occurred_at TEXT NOT NULL,
            request_id TEXT,
            section TEXT,
            position INTEGER,
            rule_score INTEGER,
            ml_probability REAL,
            content_similarity REAL,
            behavior_preference REAL,
            explicit_interest_match INTEGER,
            distance_km REAL,
            ranker_score REAL,
            weather_adverse INTEGER,
            weather_penalty INTEGER
        );
        CREATE INDEX idx_interactions_user_time
            ON user_interactions(user_id, occurred_at DESC);
        CREATE UNIQUE INDEX idx_unique_impression
            ON user_interactions(user_id, request_id, content_id)
            WHERE action = 'IMPRESSION' AND request_id IS NOT NULL;
        CREATE TABLE synthetic_dataset_metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        '''
    )


def insert_interaction(
    conn: sqlite3.Connection,
    *,
    user_id: str,
    content_id: str,
    action: str,
    occurred_at: datetime,
    request_id: str,
    section: str,
    position: int,
    rule_score: int,
    content_similarity: float,
    behavior_preference: float,
    explicit_interest_match: bool,
    distance_km: float,
    weather_adverse: bool,
    weather_penalty: int,
) -> None:
    conn.execute(
        '''INSERT INTO user_interactions(
               user_id, content_id, action, occurred_at, request_id, section,
               position, rule_score, content_similarity, behavior_preference,
               explicit_interest_match, distance_km,
               weather_adverse, weather_penalty
           ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        (
            user_id,
            content_id,
            action,
            occurred_at.isoformat(),
            request_id,
            section,
            position,
            rule_score,
            content_similarity,
            behavior_preference,
            int(explicit_interest_match),
            round(distance_km, 3),
            int(weather_adverse),
            weather_penalty,
        ),
    )


def make_personas(categories: list[str], users: int, rng: random.Random) -> list[dict]:
    if len(categories) < 3:
        raise RuntimeError('가상 취향을 만들려면 행사 카테고리가 3개 이상 필요합니다.')
    personas = []
    for index in range(users):
        shuffled = categories[:]
        rng.shuffle(shuffled)
        favorites = set(shuffled[:2])
        disliked = shuffled[2]
        affinity = {
            category: (
                rng.uniform(0.7, 1.0)
                if category in favorites
                else rng.uniform(-1.0, -0.65)
                if category == disliked
                else rng.uniform(-0.12, 0.18)
            )
            for category in categories
        }
        personas.append({
            'user_id': f'demo-user-{index + 1:03d}',
            'favorites': favorites,
            'affinity': affinity,
            'city': CITIES[index % len(CITIES)],
            'preferred_hour': rng.choice((11, 14, 18, 19, 20, 21)),
        })
    return personas


def generate(
    event_db: Path,
    output: Path,
    *,
    users: int,
    requests_per_user: int,
    candidates_per_request: int,
    seed: int,
) -> dict:
    if users < 2 or requests_per_user < 2 or candidates_per_request < 2:
        raise ValueError('users, requests-per-user, candidates는 각각 2 이상이어야 합니다.')
    events = load_candidates(event_db)
    if len(events) < candidates_per_request:
        raise RuntimeError('후보 수보다 활성 행사가 적습니다.')
    categories = sorted({event['category'] for event in events})
    rng = random.Random(seed)
    personas = make_personas(categories, users, rng)
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        output.unlink()

    start = datetime.now(timezone.utc) - timedelta(days=60)
    total_requests = users * requests_per_user
    action_counts: Counter[str] = Counter()
    request_number = 0

    with sqlite3.connect(output) as conn:
        create_schema(conn)
        for round_index in range(requests_per_user):
            for persona in personas:
                request_number += 1
                progress = (request_number - 1) / max(1, total_requests - 1)
                shown_at = start + timedelta(days=60 * progress)
                request_id = f'demo-request-{request_number:05d}'
                user_lat = persona['city'][0] + rng.uniform(-0.08, 0.08)
                user_lng = persona['city'][1] + rng.uniform(-0.08, 0.08)
                selected = rng.sample(events, candidates_per_request)
                candidates = []

                for event in selected:
                    affinity = float(persona['affinity'][event['category']])
                    interest_match = event['category'] in persona['favorites']
                    distance = calculate_distance(
                        user_lat, user_lng, event['lat'], event['lng']
                    )
                    section = rng.choices(SECTIONS, weights=(0.45, 0.3, 0.25), k=1)[0]
                    weather_adverse = (
                        get_weather_type(event) == 'outdoor'
                        and rng.random() < 0.22
                    )
                    if weather_adverse and section == 'maybeToday':
                        section = rng.choice(('onlyToday', 'fromToday'))
                    weather_penalty = rng.choice((10, 12, 16)) if weather_adverse else 0
                    content_similarity = max(0.0, min(
                        1.0,
                        0.18 + max(0.0, affinity) * 0.68 + rng.gauss(0, 0.08),
                    ))
                    rule_score = round(
                        SECTION_BASE[section]
                        + (8 if interest_match else 0)
                        - min(12.0, distance * 0.6)
                        - weather_penalty
                    )
                    hour_fit = max(
                        0.0,
                        1.0 - abs(shown_at.hour - persona['preferred_hour']) / 12.0,
                    )
                    utility = (
                        affinity * 2.1
                        + content_similarity * 1.4
                        + (0.7 if interest_match else 0.0)
                        + (0.45 if section == 'onlyToday' else 0.0)
                        + (0.55 if section == 'maybeToday' else 0.0)
                        + math.exp(-distance / 25.0) * 0.8
                        + hour_fit * 0.2
                        - (1.1 if weather_adverse else 0.0)
                        + rng.gauss(0, 0.4)
                    )
                    candidates.append({
                        'event': event,
                        'affinity': affinity,
                        'interest_match': interest_match,
                        'distance': distance,
                        'section': section,
                        'content_similarity': content_similarity,
                        'rule_score': max(0, min(99, rule_score)),
                        'utility': utility,
                        'weather_adverse': weather_adverse,
                        'weather_penalty': weather_penalty,
                    })

                candidates.sort(key=lambda item: item['rule_score'], reverse=True)
                forced_positive = max(candidates, key=lambda item: item['utility'])
                positive_created = False
                for position, candidate in enumerate(candidates):
                    common = {
                        'user_id': persona['user_id'],
                        'content_id': candidate['event']['event_id'],
                        'request_id': request_id,
                        'section': candidate['section'],
                        'position': position,
                        'rule_score': candidate['rule_score'],
                        'content_similarity': candidate['content_similarity'],
                        'behavior_preference': candidate['affinity'],
                        'explicit_interest_match': candidate['interest_match'],
                        'distance_km': candidate['distance'],
                        'weather_adverse': candidate['weather_adverse'],
                        'weather_penalty': candidate['weather_penalty'],
                    }
                    insert_interaction(
                        conn, action='IMPRESSION', occurred_at=shown_at, **common
                    )
                    action_counts['IMPRESSION'] += 1

                    # 노출보다 클릭, 클릭보다 상세 조회, 상세 조회보다 찜이
                    # 점점 드물어지는 실제 서비스형 퍼널을 만든다.
                    clicked = rng.random() < sigmoid(candidate['utility'] - 3.2)
                    if candidate is forced_positive and not positive_created:
                        clicked = True
                    if not clicked:
                        continue
                    positive_created = True
                    insert_interaction(
                        conn,
                        action='CLICK',
                        occurred_at=shown_at + timedelta(seconds=5 + position),
                        **common,
                    )
                    action_counts['CLICK'] += 1

                    detailed = rng.random() < sigmoid(candidate['utility'] - 2.2)
                    if not detailed:
                        continue
                    insert_interaction(
                        conn,
                        action='DETAIL_VIEW',
                        occurred_at=shown_at + timedelta(seconds=20 + position),
                        **common,
                    )
                    action_counts['DETAIL_VIEW'] += 1

                    if candidate['affinity'] < -0.45 and rng.random() < 0.55:
                        insert_interaction(
                            conn,
                            action='DISLIKE',
                            occurred_at=shown_at + timedelta(seconds=50 + position),
                            **common,
                        )
                        action_counts['DISLIKE'] += 1
                    elif rng.random() < sigmoid(candidate['utility'] - 4.0):
                        insert_interaction(
                            conn,
                            action='LIKE',
                            occurred_at=shown_at + timedelta(seconds=60 + position),
                            **common,
                        )
                        action_counts['LIKE'] += 1
                        if rng.random() < 0.12:
                            insert_interaction(
                                conn,
                                action='SHARE',
                                occurred_at=shown_at + timedelta(seconds=75 + position),
                                **common,
                            )
                            action_counts['SHARE'] += 1

        metadata = {
            'synthetic': True,
            'generator': 'persona-funnel-weather-v2',
            'seed': seed,
            'users': users,
            'requests': total_requests,
            'candidates_per_request': candidates_per_request,
            'action_counts': dict(action_counts),
            'created_at': datetime.now(timezone.utc).isoformat(),
        }
        conn.executemany(
            'INSERT INTO synthetic_dataset_metadata(key, value) VALUES (?, ?)',
            [(key, json.dumps(value, ensure_ascii=False)) for key, value in metadata.items()],
        )
        conn.commit()

    return metadata


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--event-db', type=Path, default=DEFAULT_DB_PATH)
    parser.add_argument('--output', type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument('--users', type=int, default=60)
    parser.add_argument('--requests-per-user', type=int, default=10)
    parser.add_argument('--candidates', type=int, default=10)
    parser.add_argument('--seed', type=int, default=42)
    args = parser.parse_args()
    metadata = generate(
        args.event_db,
        args.output,
        users=args.users,
        requests_per_user=args.requests_per_user,
        candidates_per_request=args.candidates,
        seed=args.seed,
    )
    print(json.dumps(metadata, ensure_ascii=False, indent=2))
    print(f'더미 행동 DB 저장: {args.output}')


if __name__ == '__main__':
    main()
