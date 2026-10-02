"""배치 워커(포스터·설명문)가 마지막으로 돈 시각과 결과를 남긴다.

워커는 별도 컨테이너라 로그를 보려면 서버에 들어가야 한다. 여기 남긴 상태를
`/api/v1/health` 가 읽어 주면 밖에서도 "키가 없어 꺼져 있다", "후보는 있는데
생성이 실패한다" 를 구분할 수 있다. 키 값 자체는 절대 저장하지 않는다.
"""
import sqlite3
from datetime import datetime
from pathlib import Path

import config

POSTER = "poster"
BLURB = "blurb"


def _connect() -> sqlite3.Connection:
    db_path = Path(config.INTERACTION_DB_PATH)
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(db_path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS worker_status (
            worker TEXT PRIMARY KEY,
            ran_at TEXT NOT NULL,
            key_configured INTEGER NOT NULL,
            candidates INTEGER NOT NULL DEFAULT 0,
            attempted INTEGER NOT NULL DEFAULT 0,
            generated INTEGER NOT NULL DEFAULT 0,
            note TEXT
        )
        """
    )
    conn.commit()
    return conn


def report(
    worker: str,
    *,
    key_configured: bool,
    candidates: int = 0,
    attempted: int = 0,
    generated: int = 0,
    note: str | None = None,
) -> None:
    """한 주기의 결과를 덮어쓴다. 저장 실패는 워커를 멈추지 않는다."""
    try:
        conn = _connect()
    except (OSError, sqlite3.Error):
        return
    try:
        conn.execute(
            """INSERT INTO worker_status(
                worker, ran_at, key_configured, candidates, attempted, generated, note
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(worker) DO UPDATE SET
                ran_at=excluded.ran_at,
                key_configured=excluded.key_configured,
                candidates=excluded.candidates,
                attempted=excluded.attempted,
                generated=excluded.generated,
                note=excluded.note""",
            (
                worker,
                datetime.now(config.KST).isoformat(timespec="seconds"),
                int(key_configured),
                candidates,
                attempted,
                generated,
                (note or "")[:300] or None,
            ),
        )
        conn.commit()
    except sqlite3.Error:
        pass
    finally:
        conn.close()


def read(worker: str) -> dict | None:
    """마지막 상태. 아직 한 번도 돌지 않았으면 None."""
    conn = _connect()
    try:
        row = conn.execute(
            "SELECT * FROM worker_status WHERE worker = ?", (worker,)
        ).fetchone()
    finally:
        conn.close()
    if row is None:
        return None
    return {
        "ran_at": row["ran_at"],
        "key_configured": bool(row["key_configured"]),
        "candidates": row["candidates"],
        "attempted": row["attempted"],
        "generated": row["generated"],
        "note": row["note"],
    }
