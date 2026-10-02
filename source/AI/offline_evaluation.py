'''Offline ranking evaluation using controlled synthetic recommendation requests.

This validates the ranking pipeline when real-user traffic is unavailable. It does
not establish real-world satisfaction or conversion lift.
'''

import argparse
import json
import math
import random
from collections import defaultdict
from datetime import datetime, timedelta
from pathlib import Path

from sklearn.feature_extraction import DictVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import average_precision_score, log_loss, roc_auc_score
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler

from generate_demo_training_data import (
    BASE_DIR,
    CITIES,
    DEFAULT_DB_PATH,
    KST,
    calculate_distance,
    engagement_probability,
    get_weather_type,
    load_events,
)
from ml_features import build_feature_row

DEFAULT_REPORT_PATH = BASE_DIR / 'models' / 'offline_evaluation_report.json'
RULE_WEIGHT = 0.6
ML_WEIGHT = 0.4


def build_model() -> Pipeline:
    return Pipeline(
        [
            ('vectorizer', DictVectorizer(sparse=True)),
            ('scaler', StandardScaler(with_mean=False)),
            (
                'classifier',
                LogisticRegression(max_iter=1000, class_weight='balanced', random_state=42),
            ),
        ]
    )


def make_requests(events: list[dict], request_count: int, candidates: int, seed: int) -> list[dict]:
    rng = random.Random(seed)
    categories = sorted({event['category'] for event in events})
    now = datetime.now(KST)
    start = now - timedelta(days=60)
    rows = []

    for request_index in range(request_count):
        user_id = rng.randint(1, 60)
        favorite = categories[(user_id - 1) % len(categories)]
        disliked = categories[(user_id + 2) % len(categories)]
        base_lat, base_lng = CITIES[(user_id - 1) % len(CITIES)]
        user_lat = base_lat + rng.uniform(-0.08, 0.08)
        user_lng = base_lng + rng.uniform(-0.08, 0.08)
        hour = rng.randint(9, 22)
        shown_at = start + timedelta(
            seconds=(request_index / max(1, request_count - 1)) * 60 * 86400
        )
        selected = (
            rng.sample(events, candidates)
            if candidates <= len(events)
            else rng.choices(events, k=candidates)
        )

        for event in selected:
            category = event['category']
            if category == favorite:
                preference = rng.uniform(0.65, 1.0)
            elif category == disliked:
                preference = rng.uniform(-1.0, -0.55)
            else:
                preference = rng.uniform(-0.15, 0.2)
            interest_match = category == favorite and rng.random() < 0.8
            distance = calculate_distance(user_lat, user_lng, event['lat'], event['lng'])

            roll = rng.random()
            if roll < 0.25:
                today_type, days_until_end = 'today_last', 0
            elif roll < 0.45:
                today_type, days_until_end = 'today_start', rng.randint(1, 21)
            else:
                today_type, days_until_end = 'active', rng.randint(1, 30)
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
            rows.append(
                {
                    'request_id': f'offline-{request_index + 1:05d}',
                    'shown_at': shown_at.isoformat(),
                    'features': features,
                    'label': int(rng.random() < probability),
                }
            )
    return rows


def rule_score(row: dict) -> float:
    distance = float(row['distance_km'])
    if distance <= 2:
        distance_points = 15
    elif distance <= 5:
        distance_points = 10
    elif distance <= 10:
        distance_points = 5
    else:
        distance_points = 0
    today_points = 25 if row['today_type'] == 'today_last' else 15
    value = (
        float(row['explicit_interest_match']) * 30
        + float(row['behavior_preference']) * 30
        + today_points
        + distance_points
    )
    return max(0.0, min(100.0, value))


def ranking_metrics(rows: list[dict], scores: list[float], k: int) -> dict[str, float | int]:
    grouped = defaultdict(list)
    for row, score in zip(rows, scores):
        grouped[row['request_id']].append((float(score), int(row['label'])))

    precision_values = []
    recall_values = []
    hit_values = []
    ndcg_values = []
    skipped = 0
    for items in grouped.values():
        positives = sum(label for _, label in items)
        if positives == 0:
            skipped += 1
            continue
        top = sorted(items, key=lambda item: item[0], reverse=True)[:k]
        hits = sum(label for _, label in top)
        precision_values.append(hits / len(top))
        recall_values.append(hits / positives)
        hit_values.append(float(hits > 0))
        dcg = sum(label / math.log2(rank + 2) for rank, (_, label) in enumerate(top))
        ideal_dcg = sum(
            1 / math.log2(rank + 2)
            for rank in range(min(positives, k))
        )
        ndcg_values.append(dcg / ideal_dcg)

    def mean(values: list[float]) -> float:
        return round(sum(values) / len(values), 4) if values else 0.0

    return {
        f'precision_at_{k}': mean(precision_values),
        f'recall_at_{k}': mean(recall_values),
        f'hit_rate_at_{k}': mean(hit_values),
        f'ndcg_at_{k}': mean(ndcg_values),
        'evaluated_requests': len(ndcg_values),
        'skipped_no_positive_requests': skipped,
    }


def relative_lift(baseline: float, candidate: float) -> float | None:
    if baseline == 0:
        return None
    return round((candidate - baseline) / baseline * 100, 2)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--requests', type=int, default=600)
    parser.add_argument('--candidates', type=int, default=10)
    parser.add_argument('--k', type=int, default=5)
    parser.add_argument('--seed', type=int, default=42)
    parser.add_argument('--db-path', type=Path, default=DEFAULT_DB_PATH)
    parser.add_argument('--output', type=Path, default=DEFAULT_REPORT_PATH)
    args = parser.parse_args()
    if args.requests < 10:
        raise ValueError('--requests must be at least 10')
    if args.candidates < args.k:
        raise ValueError('--candidates must be greater than or equal to --k')

    events = load_events(args.db_path)
    if not events:
        raise RuntimeError('No active events are available for evaluation.')
    rows = make_requests(events, args.requests, args.candidates, args.seed)
    split_request = int(args.requests * 0.8)
    train_ids = {f'offline-{index + 1:05d}' for index in range(split_request)}
    train_rows = [row for row in rows if row['request_id'] in train_ids]
    test_rows = [row for row in rows if row['request_id'] not in train_ids]
    train_x = [row['features'] for row in train_rows]
    train_y = [row['label'] for row in train_rows]
    test_x = [row['features'] for row in test_rows]
    test_y = [row['label'] for row in test_rows]
    if len(set(train_y)) < 2 or len(set(test_y)) < 2:
        raise RuntimeError('Train and test data must both contain positive and negative labels.')

    model = build_model()
    model.fit(train_x, train_y)
    ml_scores = model.predict_proba(test_x)[:, 1].tolist()
    rule_scores = [rule_score(row) for row in test_x]
    hybrid_scores = [
        RULE_WEIGHT * rule + ML_WEIGHT * probability * 100
        for rule, probability in zip(rule_scores, ml_scores)
    ]
    rankings = {
        'rules': ranking_metrics(test_rows, rule_scores, args.k),
        'ml': ranking_metrics(test_rows, ml_scores, args.k),
        'hybrid': ranking_metrics(test_rows, hybrid_scores, args.k),
    }
    ndcg_key = f'ndcg_at_{args.k}'
    hit_key = f'hit_rate_at_{args.k}'
    report = {
        'warning': 'Synthetic-data result; it does not prove real-user satisfaction or business lift.',
        'method': 'controlled personas and recommendation-request temporal 80/20 split',
        'seed': args.seed,
        'split': {
            'train_requests': split_request,
            'test_requests': args.requests - split_request,
            'candidates_per_request': args.candidates,
            'train_rows': len(train_rows),
            'test_rows': len(test_rows),
        },
        'positive_rate': round(sum(row['label'] for row in rows) / len(rows), 4),
        'classification': {
            'roc_auc': round(float(roc_auc_score(test_y, ml_scores)), 4),
            'average_precision': round(float(average_precision_score(test_y, ml_scores)), 4),
            'log_loss': round(float(log_loss(test_y, ml_scores)), 4),
        },
        f'ranking_at_{args.k}': rankings,
        'hybrid_lift_vs_rules_percent': {
            ndcg_key: relative_lift(rankings['rules'][ndcg_key], rankings['hybrid'][ndcg_key]),
            hit_key: relative_lift(rankings['rules'][hit_key], rankings['hybrid'][hit_key]),
        },
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(report, ensure_ascii=False, indent=2))
    print(f'Evaluation report saved: {args.output}')


if __name__ == '__main__':
    main()
