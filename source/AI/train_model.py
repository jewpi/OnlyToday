'''가상 노출·반응 데이터로 사용자 반응 확률 모델을 학습한다.'''

import argparse
import csv
import json
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import joblib
from sklearn.feature_extraction import DictVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, average_precision_score, log_loss, roc_auc_score
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler

from ml_features import FEATURE_NAMES

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DATA_PATH = BASE_DIR / 'data' / 'demo_training_data.csv'
DEFAULT_MODEL_PATH = BASE_DIR / 'models' / 'recommender.joblib'
DEFAULT_METADATA_PATH = BASE_DIR / 'models' / 'model_metadata.json'
CATEGORICAL_FEATURES = {'category', 'source', 'today_type', 'weather_type'}
MODEL_VERSION = 'engagement-logreg-demo-v1'


def load_dataset(path: Path) -> tuple[list[dict], list[int], list[dict]]:
    features, labels, metadata = [], [], []
    with path.open(encoding='utf-8-sig', newline='') as file:
        for row in csv.DictReader(file):
            feature = {
                name: row[name] if name in CATEGORICAL_FEATURES else float(row[name])
                for name in FEATURE_NAMES
            }
            features.append(feature)
            labels.append(int(row['label']))
            metadata.append(
                {
                    'user_id': int(row['user_id']),
                    'shown_at': row['shown_at'],
                }
            )
    ordered = sorted(zip(metadata, features, labels), key=lambda item: item[0]['shown_at'])
    return (
        [item[1] for item in ordered],
        [item[2] for item in ordered],
        [item[0] for item in ordered],
    )


def precision_at_k(labels: list[int], probabilities: list[float], users: list[int], k: int = 5) -> float:
    grouped = defaultdict(list)
    for label, probability, user_id in zip(labels, probabilities, users):
        grouped[user_id].append((probability, label))
    values = []
    for items in grouped.values():
        top_items = sorted(items, reverse=True)[:k]
        values.append(sum(label for _, label in top_items) / len(top_items))
    return sum(values) / len(values) if values else 0.0


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--data', type=Path, default=DEFAULT_DATA_PATH)
    parser.add_argument('--model', type=Path, default=DEFAULT_MODEL_PATH)
    parser.add_argument('--metadata', type=Path, default=DEFAULT_METADATA_PATH)
    args = parser.parse_args()

    features, labels, metadata = load_dataset(args.data)
    if len(features) < 100:
        raise RuntimeError('최소 100건 이상의 학습 데이터가 필요합니다.')
    split = int(len(features) * 0.8)
    train_x, test_x = features[:split], features[split:]
    train_y, test_y = labels[:split], labels[split:]

    model = Pipeline(
        [
            ('vectorizer', DictVectorizer(sparse=True)),
            ('scaler', StandardScaler(with_mean=False)),
            (
                'classifier',
                LogisticRegression(max_iter=1000, class_weight='balanced', random_state=42),
            ),
        ]
    )
    model.fit(train_x, train_y)
    probabilities = model.predict_proba(test_x)[:, 1]
    predictions = (probabilities >= 0.5).astype(int)

    metrics = {
        'roc_auc': round(float(roc_auc_score(test_y, probabilities)), 4),
        'average_precision': round(float(average_precision_score(test_y, probabilities)), 4),
        'accuracy': round(float(accuracy_score(test_y, predictions)), 4),
        'log_loss': round(float(log_loss(test_y, probabilities)), 4),
        'precision_at_5': round(
            precision_at_k(
                test_y,
                probabilities.tolist(),
                [item['user_id'] for item in metadata[split:]],
            ),
            4,
        ),
    }
    trained_at = datetime.now(timezone.utc).isoformat()
    bundle = {
        'model': model,
        'model_version': MODEL_VERSION,
        'trained_at': trained_at,
        'synthetic_training': True,
        'metrics': metrics,
    }
    args.model.parent.mkdir(parents=True, exist_ok=True)
    joblib.dump(bundle, args.model)

    document = {
        'model_version': MODEL_VERSION,
        'trained_at': trained_at,
        'synthetic_training': True,
        'training_samples': len(train_x),
        'test_samples': len(test_x),
        'positive_rate': round(sum(labels) / len(labels), 4),
        'metrics': metrics,
    }
    args.metadata.write_text(
        json.dumps(document, ensure_ascii=False, indent=2),
        encoding='utf-8',
    )
    print(json.dumps(document, ensure_ascii=False, indent=2))
    print(f'모델 저장: {args.model}')


if __name__ == '__main__':
    main()
