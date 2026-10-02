'''Writable user interaction storage, separate from the read-only event DB.'''
import math
import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path

import config


ACTION_WEIGHTS = {
    'IMPRESSION': 0.0,
    'CLICK': 1.0,
    'DETAIL_VIEW': 2.0,
    'LIKE': 4.0,
    'SHARE': 4.0,
    'DISLIKE': -5.0,
}

_CONTEXT_COLUMNS = {
    'client_event_id': 'TEXT',
    'request_id': 'TEXT',
    'section': 'TEXT',
    'position': 'INTEGER',
    'rule_score': 'INTEGER',
    'ml_probability': 'REAL',
    'content_similarity': 'REAL',
    'behavior_preference': 'REAL',
    'explicit_interest_match': 'INTEGER',
    'distance_km': 'REAL',
    'ranker_score': 'REAL',
    'weather_adverse': 'INTEGER',
    'weather_penalty': 'INTEGER',
}


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute('PRAGMA journal_mode=WAL')
    conn.execute('PRAGMA busy_timeout=5000')
    conn.execute(
        '''
        CREATE TABLE IF NOT EXISTS user_interactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            client_event_id TEXT,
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
        )
        '''
    )
    existing = {
        row['name'] for row in conn.execute('PRAGMA table_info(user_interactions)')
    }
    for name, column_type in _CONTEXT_COLUMNS.items():
        if name not in existing:
            conn.execute(
                f'ALTER TABLE user_interactions ADD COLUMN {name} {column_type}'
            )
    conn.execute(
        'CREATE INDEX IF NOT EXISTS idx_interactions_user_time '
        'ON user_interactions(user_id, occurred_at DESC)'
    )
    conn.execute(
        '''
        CREATE UNIQUE INDEX IF NOT EXISTS idx_unique_impression
        ON user_interactions(user_id, request_id, content_id)
        WHERE action = 'IMPRESSION' AND request_id IS NOT NULL
        '''
    )
    conn.execute(
        '''
        CREATE UNIQUE INDEX IF NOT EXISTS idx_unique_client_event
        ON user_interactions(client_event_id)
        WHERE client_event_id IS NOT NULL
        '''
    )
    conn.commit()
    return conn


def _utc_iso(value: datetime | None) -> str:
    when = value or datetime.now(timezone.utc)
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    return when.astimezone(timezone.utc).isoformat()


def record_interactions(records: list[dict]) -> int:
    if not records:
        return 0
    conn = _connect()
    try:
        cutoff = datetime.now(timezone.utc) - timedelta(
            days=config.INTERACTION_RETENTION_DAYS,
        )
        conn.execute(
            'DELETE FROM user_interactions WHERE occurred_at < ?',
            (cutoff.isoformat(),),
        )
        accepted = 0
        for record in records:
            cursor = conn.execute(
                '''
                INSERT OR IGNORE INTO user_interactions(
                    client_event_id, user_id, content_id, action, occurred_at,
                    request_id, section, position, rule_score, ml_probability,
                    content_similarity, behavior_preference,
                    explicit_interest_match, distance_km, ranker_score,
                    weather_adverse, weather_penalty
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ''',
                (
                    record.get('client_event_id'),
                    record['user_id'],
                    record['content_id'],
                    record['action'],
                    _utc_iso(record.get('occurred_at')),
                    record.get('request_id'),
                    record.get('section'),
                    record.get('position'),
                    record.get('rule_score'),
                    record.get('ml_probability'),
                    record.get('content_similarity'),
                    record.get('behavior_preference'),
                    record.get('explicit_interest_match'),
                    record.get('distance_km'),
                    record.get('ranker_score'),
                    record.get('weather_adverse'),
                    record.get('weather_penalty'),
                ),
            )
            accepted += max(0, cursor.rowcount)
        conn.commit()
        return accepted
    finally:
        conn.close()


def record_interaction(
    user_id: str,
    content_id: str,
    action: str,
    client_event_id: str | None = None,
    occurred_at: datetime | None = None,
    request_id: str | None = None,
    section: str | None = None,
    position: int | None = None,
    rule_score: int | None = None,
    ml_probability: float | None = None,
    content_similarity: float | None = None,
    behavior_preference: float | None = None,
    explicit_interest_match: bool | None = None,
    distance_km: float | None = None,
    ranker_score: float | None = None,
    weather_adverse: bool | None = None,
    weather_penalty: int | None = None,
) -> int:
    return record_interactions([{
        'client_event_id': client_event_id,
        'user_id': user_id,
        'content_id': content_id,
        'action': action,
        'occurred_at': occurred_at,
        'request_id': request_id,
        'section': section,
        'position': position,
        'rule_score': rule_score,
        'ml_probability': ml_probability,
        'content_similarity': content_similarity,
        'behavior_preference': behavior_preference,
        'explicit_interest_match': explicit_interest_match,
        'distance_km': distance_km,
        'ranker_score': ranker_score,
        'weather_adverse': weather_adverse,
        'weather_penalty': weather_penalty,
    }])


def behavior_profile(
    user_id: str,
    event_conn: sqlite3.Connection,
) -> tuple[int, dict[str, float]]:
    cutoff = datetime.now(timezone.utc) - timedelta(
        days=config.INTERACTION_RETENTION_DAYS,
    )
    try:
        conn = _connect()
        try:
            rows = conn.execute(
                '''
                SELECT content_id, action, occurred_at
                FROM user_interactions
                WHERE user_id = ? AND occurred_at >= ? AND action != 'IMPRESSION'
                ORDER BY occurred_at DESC LIMIT 1000
                ''',
                (user_id, cutoff.isoformat()),
            ).fetchall()
        finally:
            conn.close()
    except (OSError, sqlite3.Error):
        return 0, {}

    if not rows:
        return 0, {}

    event_ids = list({
        row['content_id']
        for row in rows
        if not row['content_id'].startswith('astro:')
    })
    categories: dict[str, str] = {}
    if event_ids:
        marks = ','.join('?' for _ in event_ids)
        found = event_conn.execute(
            f'SELECT event_id AS id, category FROM events WHERE event_id IN ({marks})',
            event_ids,
        ).fetchall()
        categories = {row['id']: (row['category'] or 'other') for row in found}
    now = datetime.now(timezone.utc)
    totals: dict[str, float] = {}
    for row in rows:
        category = (
            'astronomy'
            if row['content_id'].startswith('astro:')
            else categories.get(row['content_id'])
        )
        if not category:
            continue
        try:
            occurred = datetime.fromisoformat(row['occurred_at'])
            if occurred.tzinfo is None:
                occurred = occurred.replace(tzinfo=timezone.utc)
        except (TypeError, ValueError):
            occurred = now
        age_days = max(
            0.0,
            (now - occurred.astimezone(timezone.utc)).total_seconds() / 86400,
        )
        recency = math.pow(0.5, age_days / 30.0)
        totals[category] = (
            totals.get(category, 0.0)
            + ACTION_WEIGHTS.get(row['action'], 0.0) * recency
        )

    scale = max([abs(value) for value in totals.values()] or [1.0])
    preferences = {
        key: max(-1.0, min(1.0, value / scale))
        for key, value in totals.items()
    }
    return len(rows), preferences


def reachable() -> bool:
    try:
        conn = _connect()
        try:
            conn.execute('SELECT 1').fetchone()
        finally:
            conn.close()
        return True
    except (OSError, sqlite3.Error):
        return False
