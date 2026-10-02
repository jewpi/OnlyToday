'''Train a shared LambdaMART ranker from grouped recommendation impressions.

Real mode requires displayed candidates plus their subsequent actions. Demo
mode is for pipeline smoke tests only and marks the model as synthetic.
'''
import argparse
import json
import sqlite3
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import joblib
from lightgbm import LGBMRanker
from sklearn.feature_extraction import DictVectorizer
from sklearn.metrics import ndcg_score
from sklearn.pipeline import Pipeline

from generate_demo_training_data import DEFAULT_DB_PATH, load_events
from offline_evaluation import make_requests


BASE_DIR = Path(__file__).resolve().parent
DEFAULT_INTERACTION_DB = BASE_DIR.parent / 'state' / 'interactions.db'
DEFAULT_MODEL = BASE_DIR / 'models' / 'lambdamart.joblib'
DEFAULT_METADATA = BASE_DIR / 'models' / 'lambdamart_metadata.json'
ACTION_LABELS = {
    'IMPRESSION': 0, 'CLICK': 1, 'DETAIL_VIEW': 2,
    'LIKE': 4, 'SHARE': 4, 'DISLIKE': 0,
}


def build_model() -> Pipeline:
    return Pipeline([
        ('vectorizer', DictVectorizer(sparse=True)),
        ('ranker', LGBMRanker(
            objective='lambdarank', metric='ndcg', n_estimators=160,
            learning_rate=0.05, num_leaves=15, min_child_samples=10,
            random_state=42, verbosity=-1,
        )),
    ])


def demo_dataset(event_db: Path, request_count: int, candidate_count: int):
    rows = make_requests(load_events(event_db), request_count, candidate_count, 42)
    features = []
    for row in rows:
        source = row['features']
        preference = float(source['behavior_preference'])
        weather_last_chance = float(source.get('weather_last_chance', 0))
        weather_adverse = float(source.get('weather_adverse', 0))
        features.append({
            'category': source['category'], 'source': source['source'],
            'section': (
                'weatherLastChance'
                if weather_last_chance
                else source['today_type']
            ),
            'weather_type': source['weather_type'],
            'weather_last_chance': weather_last_chance,
            'weather_adverse': weather_adverse,
            'weather_penalty': float(source.get('weather_penalty', 0)),
            'explicit_interest_match': source['explicit_interest_match'],
            'behavior_preference': preference,
            'content_similarity': max(0.0, min(1.0, 0.15 + 0.65 * max(0.0, preference))),
            'rule_score': float(source['explicit_interest_match']) * 30
                          + max(0.0, preference) * 12,
            'distance_km': source['distance_km'],
            'days_until_end': source['days_until_end'], 'hour': source['hour'],
        })
    return features, [int(row['label']) for row in rows], [candidate_count] * request_count


def real_dataset(interaction_db: Path, event_db: Path):
    if not interaction_db.is_file():
        raise RuntimeError(f'행동 DB가 없습니다: {interaction_db}')
    with sqlite3.connect(interaction_db) as conn:
        conn.row_factory = sqlite3.Row
        columns = {row['name'] for row in conn.execute('PRAGMA table_info(user_interactions)')}
        if not {'request_id', 'section', 'rule_score', 'content_similarity'}.issubset(columns):
            raise RuntimeError('최신 API로 행동 DB를 갱신한 뒤 노출 로그를 수집하세요.')
        weather_select = (
            'weather_adverse' if 'weather_adverse' in columns
            else '0 AS weather_adverse'
        )
        penalty_select = (
            'weather_penalty' if 'weather_penalty' in columns
            else '0 AS weather_penalty'
        )
        records = conn.execute(
            f'''SELECT user_id, content_id, action, occurred_at, request_id,
                      section, rule_score, content_similarity, behavior_preference,
                      explicit_interest_match, distance_km,
                      {weather_select}, {penalty_select}
               FROM user_interactions WHERE request_id IS NOT NULL
               ORDER BY occurred_at, request_id, content_id'''
        ).fetchall()

    relevance, impressions = defaultdict(int), {}
    for row in records:
        key = (row['user_id'], row['request_id'], row['content_id'])
        relevance[key] = max(relevance[key], ACTION_LABELS.get(row['action'], 0))
        if row['action'] == 'IMPRESSION':
            impressions[key] = row
    ids = list({key[2] for key in impressions if not key[2].startswith('astro:')})
    with sqlite3.connect(event_db) as conn:
        conn.row_factory = sqlite3.Row
        marks = ','.join('?' for _ in ids)
        events = {row['event_id']: row for row in conn.execute(
            f'SELECT event_id, category, source, payload, end_date FROM events WHERE event_id IN ({marks})', ids
        )} if ids else {}

    grouped = defaultdict(list)
    for key, row in impressions.items():
        event = events.get(row['content_id'])
        if event is None:
            continue
        try:
            payload = json.loads(event['payload'] or '{}')
        except (TypeError, ValueError):
            payload = {}
        weather_adverse = float(row['weather_adverse'] or 0)
        weather_last_chance = float(
            row['section'] == 'maybeToday' and not weather_adverse
        )
        grouped[(row['user_id'], row['request_id'])].append(({
            'category': event['category'] or 'other',
            'source': event['source'] or 'unknown',
            'section': (
                'weatherLastChance'
                if weather_last_chance
                else row['section'] or 'unknown'
            ),
            'weather_type': str(payload.get('weather_type') or payload.get('weatherType') or 'unknown'),
            'weather_last_chance': weather_last_chance,
            'weather_adverse': weather_adverse,
            'weather_penalty': float(row['weather_penalty'] or 0),
            'content_similarity': float(row['content_similarity'] or 0.0),
            'behavior_preference': float(row['behavior_preference'] or 0.0),
            'explicit_interest_match': float(row['explicit_interest_match'] or 0.0),
            'rule_score': float(row['rule_score'] or 0.0),
            'distance_km': float(row['distance_km'] if row['distance_km'] is not None else 100.0),
            'days_until_end': float(max(
                0,
                (
                    datetime.fromisoformat(event['end_date']).date()
                    - datetime.fromisoformat(row['occurred_at']).date()
                ).days,
            )) if event['end_date'] else 30.0,
            'hour': float(datetime.fromisoformat(row['occurred_at']).hour),
        }, relevance[key]))
    groups = [items for items in grouped.values()
              if len(items) >= 2 and any(label > 0 for _, label in items)]
    if len(groups) < 50:
        raise RuntimeError(f'긍정 반응이 포함된 추천 요청이 {len(groups)}개입니다. 최소 50개가 필요합니다.')
    return (
        [feature for items in groups for feature, _ in items],
        [label for items in groups for _, label in items],
        [len(items) for items in groups],
    )


def dataset_metadata(interaction_db: Path) -> dict:
    '''Read the explicit synthetic marker without trusting the file name.'''
    try:
        with sqlite3.connect(interaction_db) as conn:
            exists = conn.execute(
                "SELECT 1 FROM sqlite_master "
                "WHERE type = 'table' AND name = 'synthetic_dataset_metadata'"
            ).fetchone()
            if not exists:
                return {}
            return {
                key: json.loads(value)
                for key, value in conn.execute(
                    'SELECT key, value FROM synthetic_dataset_metadata'
                )
            }
    except (OSError, sqlite3.Error, json.JSONDecodeError):
        return {}


def validation_scores(features: list[dict], labels: list[int], groups: list[int]) -> dict:
    '''Temporal group split for a smoke-test metric, then final training uses all rows.'''
    if len(groups) < 10:
        return {}
    split_group = max(1, int(len(groups) * 0.8))
    split_row = sum(groups[:split_group])
    train_groups = groups[:split_group]
    validation_groups = groups[split_group:]
    if not validation_groups:
        return {}
    model = build_model()
    model.fit(
        features[:split_row],
        labels[:split_row],
        ranker__group=train_groups,
    )
    predictions = model.predict(features[split_row:])
    offset = 0
    learned, rules = [], []
    for size in validation_groups:
        truth = labels[split_row + offset:split_row + offset + size]
        predicted = predictions[offset:offset + size]
        baseline = [
            float(row['rule_score'])
            for row in features[split_row + offset:split_row + offset + size]
        ]
        if any(truth):
            learned.append(float(ndcg_score([truth], [predicted], k=5)))
            rules.append(float(ndcg_score([truth], [baseline], k=5)))
        offset += size
    if not learned:
        return {}
    return {
        'method': 'temporal_group_80_20',
        'validation_groups': len(learned),
        'ndcg_at_5': round(sum(learned) / len(learned), 4),
        'rule_ndcg_at_5': round(sum(rules) / len(rules), 4),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--interaction-db', type=Path, default=DEFAULT_INTERACTION_DB)
    parser.add_argument('--event-db', type=Path, default=DEFAULT_DB_PATH)
    parser.add_argument('--model', type=Path, default=DEFAULT_MODEL)
    parser.add_argument('--metadata', type=Path, default=DEFAULT_METADATA)
    parser.add_argument('--demo', action='store_true')
    parser.add_argument('--demo-requests', type=int, default=600)
    parser.add_argument('--demo-candidates', type=int, default=10)
    args = parser.parse_args()
    if args.demo:
        features, labels, groups = demo_dataset(
            args.event_db, args.demo_requests, args.demo_candidates
        )
        source_metadata = {'synthetic': True, 'generator': 'direct-feature-demo'}
    else:
        features, labels, groups = real_dataset(args.interaction_db, args.event_db)
        source_metadata = dataset_metadata(args.interaction_db)
    validation = validation_scores(features, labels, groups)
    model = build_model()
    model.fit(features, labels, ranker__group=groups)
    trained_at = datetime.now(timezone.utc).isoformat()
    synthetic = bool(source_metadata.get('synthetic', False))
    if args.demo:
        model_version = 'lambdamart-demo-v1'
    elif synthetic:
        model_version = 'lambdamart-synthetic-weather-v3'
    else:
        model_version = f'lambdamart-{trained_at[:10]}'
    bundle = {
        'model': model, 'model_type': 'LambdaMART',
        'model_version': model_version,
        'trained_at': trained_at, 'synthetic_training': synthetic,
        'training_rows': len(features), 'training_groups': len(groups),
        'feature_schema_version': 'hybrid-weather-v3',
        'dataset': source_metadata,
        'validation': validation,
    }
    args.model.parent.mkdir(parents=True, exist_ok=True)
    joblib.dump(bundle, args.model)
    metadata = {k: v for k, v in bundle.items() if k != 'model'}
    args.metadata.write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2),
        encoding='utf-8',
    )
    print(json.dumps(metadata, ensure_ascii=False, indent=2))
    print(f'모델 저장: {args.model}')


if __name__ == '__main__':
    main()
