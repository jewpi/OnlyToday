"""콘텐츠 리뷰 저장소. 한 사람이 한 콘텐츠에 리뷰 하나(별점 + 글).

계정 사용자는 닉네임과 프로필 사진으로, 비로그인 사용자는 기기 식별자에서
만든 '익명 xxxx' 로 표시한다. 저장 위치는 다른 사용자 상태와 같은
INTERACTION_DB 다. 응답에는 작성자 식별자를 그대로 내지 않고, 요청한 사람의
것인지(mine)만 알려 준다.
"""
import hashlib
import sqlite3
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

import config

MIN_RATING = 1
MAX_RATING = 5
MAX_BODY_CHARS = 300
MAX_LIST = 200


@dataclass(frozen=True)
class Review:
    content_id: str
    user_id: str
    nickname: str
    profile_image_url: str | None
    rating: int
    body: str
    created_at: str
    updated_at: str

    def to_out(self, viewer_id: str | None) -> dict:
        return {
            "id": _review_id(self.content_id, self.user_id),
            "nickname": self.nickname,
            "profileImageUrl": self.profile_image_url,
            "rating": self.rating,
            "body": self.body,
            "createdAt": self.created_at,
            "updatedAt": self.updated_at,
            "mine": viewer_id is not None and viewer_id == self.user_id,
        }


def _review_id(content_id: str, user_id: str) -> str:
    return hashlib.sha1(f"{content_id}\n{user_id}".encode("utf-8")).hexdigest()[:16]


def anonymous_nickname(user_id: str) -> str:
    """기기 식별자에서 늘 같은 네 글자를 뽑는다. 원래 값은 드러나지 않는다."""
    digest = hashlib.sha256(user_id.encode("utf-8")).hexdigest()
    return f"익명 {digest[:4]}"


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS content_reviews (
            content_id TEXT NOT NULL,
            user_id TEXT NOT NULL,
            nickname TEXT NOT NULL,
            profile_image_url TEXT,
            rating INTEGER NOT NULL,
            body TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY(content_id, user_id)
        );

        CREATE INDEX IF NOT EXISTS idx_content_reviews_content_updated
        ON content_reviews(content_id, updated_at DESC);
        """
    )
    conn.commit()
    return conn


def _row(row: sqlite3.Row) -> Review:
    return Review(
        content_id=row["content_id"],
        user_id=row["user_id"],
        nickname=row["nickname"],
        profile_image_url=row["profile_image_url"],
        rating=int(row["rating"]),
        body=row["body"],
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def list_reviews(content_id: str) -> list[Review]:
    """최근에 고친 순. 내 리뷰를 맨 위로 올리는 것은 호출 쪽이 한다."""
    conn = _connect()
    try:
        rows = conn.execute(
            """
            SELECT * FROM content_reviews
            WHERE content_id = ?
            ORDER BY updated_at DESC, user_id
            LIMIT ?
            """,
            (content_id, MAX_LIST),
        ).fetchall()
        return [_row(row) for row in rows]
    finally:
        conn.close()


def summary(content_id: str) -> tuple[int, float | None]:
    conn = _connect()
    try:
        row = conn.execute(
            "SELECT COUNT(*) AS n, AVG(rating) AS avg FROM content_reviews WHERE content_id = ?",
            (content_id,),
        ).fetchone()
        count = int(row["n"])
        average = round(float(row["avg"]), 1) if count else None
        return count, average
    finally:
        conn.close()


def upsert(
    *,
    content_id: str,
    user_id: str,
    nickname: str,
    profile_image_url: str | None,
    rating: int,
    body: str,
) -> Review:
    if not MIN_RATING <= rating <= MAX_RATING:
        raise ValueError("별점은 1~5 사이여야 합니다.")
    text = " ".join(body.split())
    if len(text) > MAX_BODY_CHARS:
        raise ValueError(f"리뷰는 {MAX_BODY_CHARS}자까지 쓸 수 있습니다.")
    now = datetime.now(timezone.utc).isoformat()
    conn = _connect()
    try:
        conn.execute(
            """
            INSERT INTO content_reviews(
                content_id, user_id, nickname, profile_image_url,
                rating, body, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(content_id, user_id) DO UPDATE SET
                nickname = excluded.nickname,
                profile_image_url = excluded.profile_image_url,
                rating = excluded.rating,
                body = excluded.body,
                updated_at = excluded.updated_at
            """,
            (content_id, user_id, nickname, profile_image_url, rating, text, now, now),
        )
        conn.commit()
        row = conn.execute(
            "SELECT * FROM content_reviews WHERE content_id = ? AND user_id = ?",
            (content_id, user_id),
        ).fetchone()
        return _row(row)
    finally:
        conn.close()


def delete(content_id: str, user_id: str) -> bool:
    conn = _connect()
    try:
        cursor = conn.execute(
            "DELETE FROM content_reviews WHERE content_id = ? AND user_id = ?",
            (content_id, user_id),
        )
        conn.commit()
        return cursor.rowcount > 0
    finally:
        conn.close()


def count() -> int:
    conn = _connect()
    try:
        return int(conn.execute("SELECT COUNT(*) FROM content_reviews").fetchone()[0])
    finally:
        conn.close()
