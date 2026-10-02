"""신고 저장소. 리뷰·동행 모집 글·방 메시지를 사용자가 신고한다.

운영자가 따로 없으므로 최소한의 자동 조치를 둔다: 서로 다른 사람이 같은
대상을 HIDE_THRESHOLD 번 이상 신고하면 목록에서 숨긴다. 원본은 지우지 않고
남겨 두어 나중에 확인할 수 있다. 신고자 식별자는 응답에 내지 않는다.
"""
import sqlite3
from datetime import datetime, timezone
from pathlib import Path

import config

TARGET_TYPES = ("review", "meetup", "meetup_message")
REASONS = ("spam", "abuse", "inappropriate", "other")
MAX_DETAIL_CHARS = 200
HIDE_THRESHOLD = 3


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS content_reports (
            target_type TEXT NOT NULL,
            target_id TEXT NOT NULL,
            reporter_user_id TEXT NOT NULL,
            reason TEXT NOT NULL,
            detail TEXT NOT NULL,
            created_at TEXT NOT NULL,
            PRIMARY KEY(target_type, target_id, reporter_user_id)
        );
        CREATE INDEX IF NOT EXISTS idx_content_reports_target
        ON content_reports(target_type, target_id);
        """
    )
    conn.commit()
    return conn


def report(
    *,
    target_type: str,
    target_id: str,
    reporter_user_id: str,
    reason: str,
    detail: str,
) -> tuple[int, bool]:
    """신고를 기록하고 (누적 신고 수, 숨김 여부) 를 돌려준다.

    같은 사람이 같은 대상을 다시 신고하면 사유만 갱신되고 수는 늘지 않는다.
    """
    if target_type not in TARGET_TYPES:
        raise ValueError("신고할 수 없는 대상입니다.")
    if reason not in REASONS:
        raise ValueError("신고 사유가 올바르지 않습니다.")
    text = " ".join(detail.split())[:MAX_DETAIL_CHARS]
    conn = _connect()
    try:
        conn.execute(
            """
            INSERT INTO content_reports(
                target_type, target_id, reporter_user_id, reason, detail, created_at
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(target_type, target_id, reporter_user_id) DO UPDATE SET
                reason = excluded.reason,
                detail = excluded.detail,
                created_at = excluded.created_at
            """,
            (
                target_type, target_id, reporter_user_id, reason, text,
                datetime.now(timezone.utc).isoformat(),
            ),
        )
        conn.commit()
        total = int(conn.execute(
            "SELECT COUNT(*) FROM content_reports WHERE target_type = ? AND target_id = ?",
            (target_type, target_id),
        ).fetchone()[0])
        return total, total >= HIDE_THRESHOLD
    finally:
        conn.close()


def hidden_ids(target_type: str, ids: list[str]) -> set[str]:
    """[ids] 중 숨겨야 할 것. 목록을 내보내기 전에 한 번 부른다."""
    if not ids:
        return set()
    conn = _connect()
    try:
        marks = ",".join("?" * len(ids))
        rows = conn.execute(
            f"""
            SELECT target_id FROM content_reports
            WHERE target_type = ? AND target_id IN ({marks})
            GROUP BY target_id HAVING COUNT(*) >= ?
            """,
            (target_type, *ids, HIDE_THRESHOLD),
        ).fetchall()
        return {r["target_id"] for r in rows}
    finally:
        conn.close()


def count() -> int:
    conn = _connect()
    try:
        return int(conn.execute("SELECT COUNT(*) FROM content_reports").fetchone()[0])
    finally:
        conn.close()
