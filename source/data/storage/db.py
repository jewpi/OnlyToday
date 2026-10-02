"""
SQLite 저장 레이어.

테이블 3개:
- events: 검증 통과한 이벤트 (raw_data 원본 포함)
- quarantine: Tier 1 결측 격리 데이터
- collect_log: 수집 실행 기록 → 소스별 성공/실패/결측률 지표의 원천 (자소서 숫자!)
"""
import hashlib
import json
import os
import sqlite3
from datetime import datetime

import config
from schemas.event import Event, QuarantinedEvent

SCHEMA = """
CREATE TABLE IF NOT EXISTS events (
    event_id     TEXT PRIMARY KEY,
    title        TEXT NOT NULL,
    category     TEXT NOT NULL,
    start_date   TEXT,
    end_date     TEXT NOT NULL,
    lat          REAL NOT NULL,
    lng          REAL NOT NULL,
    source       TEXT NOT NULL,
    source_url   TEXT NOT NULL,
    payload      TEXT NOT NULL,   -- Event 전체 JSON (raw_data 포함)
    crawled_at   TEXT NOT NULL,
    updated_at   TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_events_end_date ON events(end_date);
CREATE INDEX IF NOT EXISTS idx_events_category ON events(category);

-- fingerprint 가 필요한 이유: 파이프라인은 매일 돌고, 같은 불량 레코드가
-- 매번 다시 격리된다. append-only 로 두면 실행 횟수만큼 행이 불어나
-- '소스별 결측률' 지표가 그만큼 부풀려진다. 같은 원본은 한 행으로 유지한다.
CREATE TABLE IF NOT EXISTS quarantine (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    source         TEXT NOT NULL,
    missing_fields TEXT NOT NULL,
    reason         TEXT,
    raw_data       TEXT NOT NULL,
    quarantined_at TEXT NOT NULL,
    fingerprint    TEXT
);
-- 유니크 인덱스는 여기가 아니라 _migrate() 에서 만든다.
-- 기존 DB 는 ALTER TABLE 로 컬럼을 먼저 추가해야 하는데, SCHEMA 는 그보다
-- 앞서 실행되므로 여기서 인덱스를 만들면 'no such column: fingerprint' 로 깨진다.

CREATE TABLE IF NOT EXISTS collect_log (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    source       TEXT NOT NULL,
    started_at   TEXT NOT NULL,
    success_cnt  INTEGER NOT NULL,
    failed_cnt   INTEGER NOT NULL,
    note         TEXT
);

CREATE TABLE IF NOT EXISTS astro_events (
    locdate     TEXT NOT NULL,
    seq         INTEGER NOT NULL,
    title       TEXT,
    event       TEXT NOT NULL,
    event_time  TEXT,
    crawled_at  TEXT NOT NULL,
    PRIMARY KEY (locdate, seq, event)
);

-- '혹시 오늘?' 날씨 판정 결과. 배치가 쓰고 서빙 API 가 읽기만 한다.
-- base_date 를 키에 포함하는 이유: 판정은 '오늘 기준' 결과라 날짜가 바뀌면
-- 무효다. 날짜별로 남겨두면 어제 판정이 오늘 노출되는 일이 없고, 나중에
-- "예보가 맞았나" 를 되돌아볼 수도 있다.

CREATE TABLE IF NOT EXISTS weather_verdict (
    event_id       TEXT NOT NULL,
    base_date      TEXT NOT NULL,
    is_last_chance INTEGER NOT NULL,
    reason         TEXT NOT NULL,
    is_adverse_today INTEGER NOT NULL DEFAULT 0,
    rain_expected    INTEGER NOT NULL DEFAULT 0,
    heatwave         INTEGER NOT NULL DEFAULT 0,
    adverse_reason   TEXT,
    computed_at    TEXT NOT NULL,
    PRIMARY KEY (event_id, base_date)
);
CREATE INDEX IF NOT EXISTS idx_wv_base ON weather_verdict(base_date, is_last_chance);

CREATE TABLE IF NOT EXISTS geocode_cache (
    query       TEXT PRIMARY KEY,
    lat         REAL,
    lng         REAL,
    hit_count   INTEGER NOT NULL DEFAULT 1,
    created_at  TEXT NOT NULL
);

"""


def _fingerprint(source: str, raw_data) -> str:
    """
    같은 원본 레코드를 같은 값으로 식별한다.

    sort_keys=True 인 이유: 파싱 순서에 따라 dict 순서가 달라지면 같은
    레코드가 다른 지문을 갖게 되어 중복 제거가 무력해진다.
    """
    if isinstance(raw_data, str):
        try:
            raw_data = json.loads(raw_data)
        except (json.JSONDecodeError, TypeError):
            pass
    body = json.dumps(raw_data, sort_keys=True, ensure_ascii=False, default=str)
    return hashlib.sha256(f"{source}\x00{body}".encode()).hexdigest()


def _migrate(conn: sqlite3.Connection) -> None:
    """기존 DB 를 새 스키마로 올린다. 여러 번 실행해도 안전하다."""
    cols = {r[1] for r in conn.execute("PRAGMA table_info(quarantine)")}
    if "fingerprint" not in cols:
        conn.execute("ALTER TABLE quarantine ADD COLUMN fingerprint TEXT")
        rows = conn.execute("SELECT id, source, raw_data FROM quarantine").fetchall()
        conn.executemany(
            "UPDATE quarantine SET fingerprint=? WHERE id=?",
            [(_fingerprint(src, raw), rid) for rid, src, raw in rows],
        )
        # 이미 쌓인 중복 제거. 가장 작은 id 를 남겨 '최초 격리 시각' 을 보존한다.
        conn.execute(
            "DELETE FROM quarantine WHERE id NOT IN "
            "(SELECT MIN(id) FROM quarantine GROUP BY fingerprint)"
        )
        conn.commit()
    # 인덱스는 스키마에도 있지만, 마이그레이션 직후에도 반드시 있어야 한다.
    conn.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_quarantine_fp "
                 "ON quarantine(fingerprint)")

    # 기존 운영 DB의 weather_verdict를 중단 없이 확장한다. API는 배치가
    # 갱신되기 전에도 구형 스키마를 읽을 수 있도록 별도로 방어한다.
    weather_cols = {
        r[1] for r in conn.execute("PRAGMA table_info(weather_verdict)")
    }
    weather_additions = {
        "is_adverse_today": "INTEGER NOT NULL DEFAULT 0",
        "rain_expected": "INTEGER NOT NULL DEFAULT 0",
        "heatwave": "INTEGER NOT NULL DEFAULT 0",
        "adverse_reason": "TEXT",
    }
    for name, definition in weather_additions.items():
        if name not in weather_cols:
            conn.execute(
                f"ALTER TABLE weather_verdict ADD COLUMN {name} {definition}"
            )
    conn.commit()


def get_conn() -> sqlite3.Connection:
    os.makedirs(os.path.dirname(config.DB_PATH), exist_ok=True)
    conn = sqlite3.connect(config.DB_PATH)
    conn.executescript(SCHEMA)
    _migrate(conn)
    return conn


def upsert_events(conn: sqlite3.Connection, events: list[Event]) -> None:
    now = datetime.now().isoformat()
    rows = [
        (
            e.event_id, e.title, e.category.value,
            e.start_date.isoformat() if e.start_date else None,
            e.end_date.isoformat(),
            e.location_point.lat, e.location_point.lng,
            e.source, e.source_url,
            e.model_dump_json(), e.crawled_at.isoformat(), now,
        )
        for e in events
    ]
    conn.executemany(
        """INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
           ON CONFLICT(event_id) DO UPDATE SET
             title=excluded.title, end_date=excluded.end_date,
             payload=excluded.payload, updated_at=excluded.updated_at""",
        rows,
    )
    conn.commit()


def insert_quarantine(conn: sqlite3.Connection, items: list[QuarantinedEvent]) -> int:
    """
    격리 데이터 적재. 같은 원본은 다시 넣지 않는다 (INSERT OR IGNORE + 지문).
    새로 격리된 건수를 반환한다.
    """
    before = conn.execute("SELECT COUNT(*) FROM quarantine").fetchone()[0]
    conn.executemany(
        "INSERT OR IGNORE INTO quarantine "
        "(source, missing_fields, reason, raw_data, quarantined_at, fingerprint) "
        "VALUES (?,?,?,?,?,?)",
        [
            (q.source, json.dumps(q.missing_fields, ensure_ascii=False), q.reason,
             json.dumps(q.raw_data, ensure_ascii=False, default=str),
             q.quarantined_at.isoformat(),
             _fingerprint(q.source, q.raw_data))
            for q in items
        ],
    )
    conn.commit()
    return conn.execute("SELECT COUNT(*) FROM quarantine").fetchone()[0] - before


def log_collection(conn: sqlite3.Connection, source: str, started_at: datetime,
                   success: int, failed: int, note: str = "") -> None:
    conn.execute(
        "INSERT INTO collect_log (source, started_at, success_cnt, failed_cnt, note) "
        "VALUES (?,?,?,?,?)",
        (source, started_at.isoformat(), success, failed, note),
    )
    conn.commit()

def upsert_astro_events(conn: sqlite3.Connection, items: list[dict]) -> None:
    conn.executemany(
        """INSERT INTO astro_events (locdate, seq, title, event, event_time, crawled_at)
           VALUES (:locdate, :seq, :title, :event, :event_time, :crawled_at)
           ON CONFLICT(locdate, seq, event) DO UPDATE SET
             title=excluded.title, event_time=excluded.event_time,
             crawled_at=excluded.crawled_at""",
        items,
    )
    conn.commit()

def upsert_weather_verdicts(conn: sqlite3.Connection, rows: list[dict]) -> None:
    """날씨 판정 결과 적재. 같은 (event_id, base_date) 는 덮어쓴다 (재실행 안전)."""
    conn.executemany(
        """INSERT INTO weather_verdict
             (event_id, base_date, is_last_chance, reason,
              is_adverse_today, rain_expected, heatwave, adverse_reason,
              computed_at)
           VALUES (:event_id, :base_date, :is_last_chance, :reason,
                   :is_adverse_today, :rain_expected, :heatwave,
                   :adverse_reason, :computed_at)
           ON CONFLICT(event_id, base_date) DO UPDATE SET
             is_last_chance=excluded.is_last_chance,
             reason=excluded.reason,
             is_adverse_today=excluded.is_adverse_today,
             rain_expected=excluded.rain_expected,
             heatwave=excluded.heatwave,
             adverse_reason=excluded.adverse_reason,
             computed_at=excluded.computed_at""",
        rows,
    )
    conn.commit()


def replace_weather_verdicts(
    conn: sqlite3.Connection,
    base_date: str,
    rows: list[dict],
) -> None:
    """특정 기준일의 판정을 원자적으로 교체해 재실행 시 잔여 행을 없앤다."""
    with conn:
        conn.execute(
            "DELETE FROM weather_verdict WHERE base_date = ?",
            (base_date,),
        )
        if rows:
            conn.executemany(
                """INSERT INTO weather_verdict
                     (event_id, base_date, is_last_chance, reason,
                      is_adverse_today, rain_expected, heatwave,
                      adverse_reason, computed_at)
                   VALUES (:event_id, :base_date, :is_last_chance, :reason,
                           :is_adverse_today, :rain_expected, :heatwave,
                           :adverse_reason, :computed_at)""",
                rows,
            )


def prune_weather_verdicts(conn: sqlite3.Connection, keep_from: str) -> int:
    """keep_from 이전 base_date 판정 삭제. 매일 쌓이므로 주기적으로 비운다."""
    cur = conn.execute("DELETE FROM weather_verdict WHERE base_date < ?", (keep_from,))
    conn.commit()
    return cur.rowcount
