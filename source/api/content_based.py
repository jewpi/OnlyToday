'''Content-based personalization from event metadata and account behavior.

Character n-grams work for Korean without a tokenizer, keep serving lightweight,
and give unseen events a score as soon as title/category/description arrive.
Generated poster images are intentionally excluded from the representation.
'''
import json
import math
import sqlite3
from collections import defaultdict
from datetime import datetime, timedelta, timezone

from scipy.sparse import csr_matrix
from sklearn.feature_extraction.text import TfidfVectorizer

import config
from interaction_store import ACTION_WEIGHTS, _connect
from mapping import to_app_category


def _payload(value: str | None) -> dict:
    try:
        parsed = json.loads(value or '{}')
    except (TypeError, ValueError):
        return {}
    return parsed if isinstance(parsed, dict) else {}


def event_document(row) -> str:
    payload = _payload(row['payload'])
    tags = payload.get('tags') or []
    if not isinstance(tags, list):
        tags = []
    app_category = to_app_category(row['category'], tags)
    pieces = [
        str(row['title'] or ''),
        str(row['category'] or ''),
        app_category,
        str(payload.get('description') or payload.get('summary') or ''),
        str(payload.get('location_name') or ''),
        ' '.join(str(tag) for tag in tags[:20]),
    ]
    return ' '.join(piece.strip() for piece in pieces if piece).strip()


def _history(user_id: str, event_conn: sqlite3.Connection) -> list[tuple[str, float]]:
    return [(doc, weight) for _title, doc, weight in _history_rows(user_id, event_conn)]


def _history_rows(
    user_id: str,
    event_conn: sqlite3.Connection,
) -> list[tuple[str, str, float]]:
    '''(title, document, weight) per interacted event, recency-decayed.'''
    cutoff = datetime.now(timezone.utc) - timedelta(days=config.INTERACTION_RETENTION_DAYS)
    conn = _connect()
    try:
        records = conn.execute(
            '''SELECT content_id, action, occurred_at FROM user_interactions
               WHERE user_id = ? AND occurred_at >= ? AND action != 'IMPRESSION'
               ORDER BY occurred_at DESC LIMIT 1000''',
            (user_id, cutoff.isoformat()),
        ).fetchall()
    finally:
        conn.close()
    if not records:
        return []
    now = datetime.now(timezone.utc)
    weights = defaultdict(float)
    for record in records:
        weight = ACTION_WEIGHTS.get(record['action'], 0.0)
        if not weight or record['content_id'].startswith('astro:'):
            continue
        try:
            occurred = datetime.fromisoformat(record['occurred_at'])
            if occurred.tzinfo is None:
                occurred = occurred.replace(tzinfo=timezone.utc)
            age = max(0.0, (now - occurred.astimezone(timezone.utc)).total_seconds() / 86400)
        except (TypeError, ValueError):
            age = 0.0
        weights[record['content_id']] += weight * math.pow(0.5, age / 30.0)
    ids = list(weights)
    if not ids:
        return []
    marks = ','.join('?' for _ in ids)
    rows = event_conn.execute(
        f'SELECT event_id, title, category, payload FROM events WHERE event_id IN ({marks})',
        ids,
    ).fetchall()
    return [
        (str(row['title'] or ''), event_document(row), weights[row['event_id']])
        for row in rows
    ]


def content_scores(user_id: str, event_conn: sqlite3.Connection, candidates: list) -> dict[str, float]:
    '''Return cosine similarity in [0, 1]; no behavior means no personalization.'''
    return {
        event_id: score
        for event_id, (score, _anchor) in content_matches(user_id, event_conn, candidates).items()
    }


def content_matches(
    user_id: str,
    event_conn: sqlite3.Connection,
    candidates: list,
) -> dict[str, tuple[float, str | None]]:
    '''Similarity plus the title of the positively-weighted history item that
    resembles each candidate most. The anchor lets the card say *which* past
    event a recommendation is similar to instead of only carrying a score.'''
    history = [
        (title, doc, weight)
        for title, doc, weight in _history_rows(user_id, event_conn)
        if doc and weight
    ]
    valid = [(item.id, event_document(row)) for item, row in candidates if row is not None]
    if not history or not valid:
        return {}
    documents = [doc for _, doc, _ in history] + [doc for _, doc in valid]
    vectorizer = TfidfVectorizer(analyzer='char', ngram_range=(2, 4), min_df=1, max_features=20000)
    matrix = vectorizer.fit_transform(documents)
    history_matrix = matrix[:len(history)]
    positive = [max(0.0, weight) for _, _, weight in history]
    negative = [max(0.0, -weight) for _, _, weight in history]
    positive_total = sum(positive)
    if positive_total <= 0:
        return {}
    user = csr_matrix(history_matrix.multiply(
        [[weight / positive_total] for weight in positive]
    ).sum(axis=0))
    negative_total = sum(negative)
    if negative_total:
        user -= 0.5 * csr_matrix(history_matrix.multiply(
            [[weight / negative_total] for weight in negative]
        ).sum(axis=0))
    norm = math.sqrt(float(user.multiply(user).sum()))
    if norm <= 0:
        return {}
    candidate_matrix = matrix[len(history):]
    similarity = candidate_matrix.dot(user.T) / norm

    # TF-IDF rows are L2-normalised, so the plain dot product is the cosine.
    # Only liked/clicked (positive) history may serve as an anchor: a disliked
    # event must never be quoted as the reason something is recommended.
    pairwise = candidate_matrix.dot(history_matrix.T).toarray()
    positive_index = [index for index, weight in enumerate(positive) if weight > 0]
    result: dict[str, tuple[float, str | None]] = {}
    for index, (event_id, _) in enumerate(valid):
        score = max(0.0, min(1.0, float(similarity[index, 0])))
        anchor = None
        if positive_index:
            best = max(positive_index, key=lambda h: pairwise[index, h])
            if pairwise[index, best] > 0 and history[best][0]:
                anchor = history[best][0]
        result[event_id] = (score, anchor)
    return result
