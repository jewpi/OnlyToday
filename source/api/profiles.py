"""표시 이름(닉네임) 저장소.

계정 사용자는 users.nickname 을 바꾸고 nickname_custom 을 켜서 다음 로그인 때
소셜 닉네임으로 덮이지 않게 한다. 비로그인 사용자는 기기 식별자별로
anonymous_profiles 에 둔다. 바꾼 이름은 이미 남긴 리뷰·모집 참여·메시지에도
반영해, 사용자가 보기에 이름이 한 번에 바뀐다.
"""
import sqlite3
from datetime import datetime, timezone
from pathlib import Path

import config

MIN_CHARS = 2
MAX_CHARS = 12


class NicknameError(ValueError):
    """사용자에게 그대로 보여 줄 수 있는 실패."""


def normalize(raw: str) -> str:
    text = " ".join(raw.split())
    if any(ord(ch) < 32 for ch in text):
        raise NicknameError("닉네임에 쓸 수 없는 문자가 있어요.")
    if len(text) < MIN_CHARS:
        raise NicknameError(f"닉네임은 {MIN_CHARS}자 이상이어야 해요.")
    if len(text) > MAX_CHARS:
        raise NicknameError(f"닉네임은 {MAX_CHARS}자까지예요.")
    if text.startswith("익명"):
        raise NicknameError("'익명'으로 시작하는 이름은 쓸 수 없어요.")
    return text


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS anonymous_profiles (
            user_id TEXT PRIMARY KEY,
            nickname TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        """
    )
    conn.commit()
    return conn


def _table_exists(conn: sqlite3.Connection, name: str) -> bool:
    return conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", (name,)
    ).fetchone() is not None


def nickname_for(user_id: str) -> str | None:
    """비로그인 사용자가 정한 이름. 없으면 None."""
    conn = _connect()
    try:
        row = conn.execute(
            "SELECT nickname FROM anonymous_profiles WHERE user_id = ?", (user_id,)
        ).fetchone()
        return row["nickname"] if row else None
    finally:
        conn.close()


def _propagate(conn: sqlite3.Connection, user_id: str, nickname: str) -> None:
    """이미 남긴 글의 표시 이름을 새 이름으로 바꾼다. 테이블이 아직 없으면 건너뛴다."""
    for table in ("content_reviews", "meetup_members", "meetup_messages"):
        if _table_exists(conn, table):
            conn.execute(
                f"UPDATE {table} SET nickname = ? WHERE user_id = ?", (nickname, user_id)
            )


def set_anonymous_nickname(user_id: str, raw: str) -> str:
    nickname = normalize(raw)
    conn = _connect()
    try:
        conn.execute(
            """
            INSERT INTO anonymous_profiles(user_id, nickname, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(user_id) DO UPDATE SET
                nickname = excluded.nickname, updated_at = excluded.updated_at
            """,
            (user_id, nickname, datetime.now(timezone.utc).isoformat()),
        )
        _propagate(conn, user_id, nickname)
        conn.commit()
        return nickname
    finally:
        conn.close()


def set_account_nickname(user_id: str, raw: str) -> str:
    """계정 닉네임을 바꾸고 다음 로그인에도 유지되게 표시한다."""
    nickname = normalize(raw)
    conn = _connect()
    try:
        if not _table_exists(conn, "users"):
            raise NicknameError("계정 저장소를 찾을 수 없어요.")
        conn.execute(
            """
            UPDATE users SET nickname = ?, nickname_custom = 1, updated_at = ?
            WHERE id = ?
            """,
            (nickname, datetime.now(timezone.utc).isoformat(), user_id),
        )
        _propagate(conn, user_id, nickname)
        conn.commit()
        return nickname
    finally:
        conn.close()
