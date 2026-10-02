"""동행 모집 저장소. 콘텐츠마다 '같이 갈 사람' 모집 글과 참여자, 방 안 대화.

모집 글은 콘텐츠 종료일이 지나면 목록에서 사라진다(오늘만 컨셉). 참여자만
대화를 읽고 쓴다. 대화는 실시간 연결 없이 앱이 몇 초마다 새 글을 당겨 간다.
저장 위치는 다른 사용자 상태와 같은 INTERACTION_DB 다. 응답에는 사용자
식별자를 내지 않고 요청한 사람 기준의 mine/joined 만 준다.
"""
import hashlib
import sqlite3
from dataclasses import dataclass
from datetime import date, datetime, timezone
from pathlib import Path
from uuid import uuid4

import config

MIN_CAPACITY = 2
MAX_CAPACITY = 4
MAX_MEET_AT_CHARS = 60
MAX_NOTE_CHARS = 100
MAX_MESSAGE_CHARS = 300
MAX_MESSAGES = 200


class MeetupError(ValueError):
    """사용자에게 그대로 보여 줄 수 있는 실패."""


@dataclass(frozen=True)
class Member:
    user_id: str
    nickname: str
    profile_image_url: str | None
    joined_at: str


@dataclass(frozen=True)
class Meetup:
    id: str
    content_id: str
    host_user_id: str
    capacity: int
    meet_at: str
    note: str
    end_date: str
    created_at: str
    members: tuple[Member, ...]

    def to_out(self, viewer_id: str | None) -> dict:
        host = next((m for m in self.members if m.user_id == self.host_user_id), None)
        return {
            "id": self.id,
            "hostNickname": host.nickname if host else "익명",
            "hostProfileImageUrl": host.profile_image_url if host else None,
            "capacity": self.capacity,
            "memberCount": len(self.members),
            "members": [
                {"nickname": m.nickname, "profileImageUrl": m.profile_image_url,
                 "mine": viewer_id is not None and m.user_id == viewer_id}
                for m in self.members
            ],
            "meetAt": self.meet_at,
            "note": self.note,
            "endDate": self.end_date,
            "createdAt": self.created_at,
            "mine": viewer_id is not None and viewer_id == self.host_user_id,
            "joined": viewer_id is not None and any(m.user_id == viewer_id for m in self.members),
            "full": len(self.members) >= self.capacity,
        }


@dataclass(frozen=True)
class Message:
    id: str
    meetup_id: str
    user_id: str
    nickname: str
    body: str
    created_at: str

    def to_out(self, viewer_id: str | None) -> dict:
        return {
            "id": self.id,
            "nickname": self.nickname,
            "body": self.body,
            "createdAt": self.created_at,
            "mine": viewer_id is not None and viewer_id == self.user_id,
        }


def anonymous_nickname(user_id: str) -> str:
    digest = hashlib.sha256(user_id.encode("utf-8")).hexdigest()
    return f"익명 {digest[:4]}"


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS meetups (
            id TEXT PRIMARY KEY,
            content_id TEXT NOT NULL,
            host_user_id TEXT NOT NULL,
            capacity INTEGER NOT NULL,
            meet_at TEXT NOT NULL,
            note TEXT NOT NULL,
            end_date TEXT NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_meetups_content_end
        ON meetups(content_id, end_date, created_at);

        CREATE TABLE IF NOT EXISTS meetup_members (
            meetup_id TEXT NOT NULL REFERENCES meetups(id) ON DELETE CASCADE,
            user_id TEXT NOT NULL,
            nickname TEXT NOT NULL,
            profile_image_url TEXT,
            joined_at TEXT NOT NULL,
            PRIMARY KEY(meetup_id, user_id)
        );

        CREATE TABLE IF NOT EXISTS meetup_messages (
            id TEXT PRIMARY KEY,
            meetup_id TEXT NOT NULL REFERENCES meetups(id) ON DELETE CASCADE,
            user_id TEXT NOT NULL,
            nickname TEXT NOT NULL,
            body TEXT NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_meetup_messages_room
        ON meetup_messages(meetup_id, created_at);
        """
    )
    conn.execute("PRAGMA foreign_keys=ON")
    conn.commit()
    return conn


def _members(conn: sqlite3.Connection, meetup_id: str) -> tuple[Member, ...]:
    rows = conn.execute(
        "SELECT * FROM meetup_members WHERE meetup_id = ? ORDER BY joined_at, user_id",
        (meetup_id,),
    ).fetchall()
    return tuple(
        Member(r["user_id"], r["nickname"], r["profile_image_url"], r["joined_at"])
        for r in rows
    )


def _meetup(conn: sqlite3.Connection, row: sqlite3.Row) -> Meetup:
    return Meetup(
        id=row["id"],
        content_id=row["content_id"],
        host_user_id=row["host_user_id"],
        capacity=int(row["capacity"]),
        meet_at=row["meet_at"],
        note=row["note"],
        end_date=row["end_date"],
        created_at=row["created_at"],
        members=_members(conn, row["id"]),
    )


def _get(conn: sqlite3.Connection, meetup_id: str) -> Meetup:
    row = conn.execute("SELECT * FROM meetups WHERE id = ?", (meetup_id,)).fetchone()
    if row is None:
        raise MeetupError("모집 글이 없거나 이미 닫혔습니다.")
    return _meetup(conn, row)


def get(meetup_id: str) -> Meetup:
    conn = _connect()
    try:
        return _get(conn, meetup_id)
    finally:
        conn.close()


def list_open(content_id: str, today: date) -> list[Meetup]:
    """종료일이 지나지 않은 모집 글. 새 글이 위."""
    conn = _connect()
    try:
        rows = conn.execute(
            """
            SELECT * FROM meetups
            WHERE content_id = ? AND end_date >= ?
            ORDER BY created_at DESC
            """,
            (content_id, today.isoformat()),
        ).fetchall()
        return [_meetup(conn, r) for r in rows]
    finally:
        conn.close()


def count_open(content_id: str, today: date) -> int:
    conn = _connect()
    try:
        return int(conn.execute(
            "SELECT COUNT(*) FROM meetups WHERE content_id = ? AND end_date >= ?",
            (content_id, today.isoformat()),
        ).fetchone()[0])
    finally:
        conn.close()


def create(
    *,
    content_id: str,
    host_user_id: str,
    nickname: str,
    profile_image_url: str | None,
    capacity: int,
    meet_at: str,
    note: str,
    end_date: date,
    today: date,
) -> Meetup:
    if not MIN_CAPACITY <= capacity <= MAX_CAPACITY:
        raise MeetupError(f"인원은 {MIN_CAPACITY}~{MAX_CAPACITY}명이어야 합니다.")
    meet_at = " ".join(meet_at.split())
    note = " ".join(note.split())
    if not meet_at:
        raise MeetupError("만날 시간과 장소를 적어 주세요.")
    if len(meet_at) > MAX_MEET_AT_CHARS or len(note) > MAX_NOTE_CHARS:
        raise MeetupError("글이 너무 길어요.")
    if end_date < today:
        raise MeetupError("이미 끝난 콘텐츠에는 모집할 수 없어요.")
    now = _now()
    meetup_id = uuid4().hex[:16]
    conn = _connect()
    try:
        # 한 사람이 같은 콘텐츠에 모집 글을 여러 개 올리지 못하게 한다.
        dup = conn.execute(
            "SELECT 1 FROM meetups WHERE content_id = ? AND host_user_id = ? AND end_date >= ?",
            (content_id, host_user_id, today.isoformat()),
        ).fetchone()
        if dup:
            raise MeetupError("이 콘텐츠에 이미 올린 모집 글이 있어요.")
        conn.execute(
            """
            INSERT INTO meetups(id, content_id, host_user_id, capacity, meet_at, note, end_date, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (meetup_id, content_id, host_user_id, capacity, meet_at, note, end_date.isoformat(), now),
        )
        conn.execute(
            """
            INSERT INTO meetup_members(meetup_id, user_id, nickname, profile_image_url, joined_at)
            VALUES (?, ?, ?, ?, ?)
            """,
            (meetup_id, host_user_id, nickname, profile_image_url, now),
        )
        conn.commit()
        return _get(conn, meetup_id)
    finally:
        conn.close()


def join(meetup_id: str, user_id: str, nickname: str, profile_image_url: str | None) -> Meetup:
    conn = _connect()
    try:
        meetup = _get(conn, meetup_id)
        if any(m.user_id == user_id for m in meetup.members):
            return meetup
        if len(meetup.members) >= meetup.capacity:
            raise MeetupError("이미 인원이 다 찼어요.")
        conn.execute(
            """
            INSERT INTO meetup_members(meetup_id, user_id, nickname, profile_image_url, joined_at)
            VALUES (?, ?, ?, ?, ?)
            """,
            (meetup_id, user_id, nickname, profile_image_url, _now()),
        )
        conn.commit()
        return _get(conn, meetup_id)
    finally:
        conn.close()


def leave(meetup_id: str, user_id: str) -> Meetup | None:
    """참여를 그만둔다. 주인이 나가면 모집 글이 닫히고 None 을 돌려준다."""
    conn = _connect()
    try:
        meetup = _get(conn, meetup_id)
        if meetup.host_user_id == user_id:
            conn.execute("DELETE FROM meetups WHERE id = ?", (meetup_id,))
            conn.commit()
            return None
        conn.execute(
            "DELETE FROM meetup_members WHERE meetup_id = ? AND user_id = ?",
            (meetup_id, user_id),
        )
        conn.commit()
        return _get(conn, meetup_id)
    finally:
        conn.close()


def is_member(meetup_id: str, user_id: str) -> bool:
    conn = _connect()
    try:
        return conn.execute(
            "SELECT 1 FROM meetup_members WHERE meetup_id = ? AND user_id = ?",
            (meetup_id, user_id),
        ).fetchone() is not None
    finally:
        conn.close()


def messages(meetup_id: str, after: str | None = None) -> list[Message]:
    """[after](ISO 시각) 이후에 온 메시지만. 처음엔 최근 MAX_MESSAGES 개."""
    conn = _connect()
    try:
        if after:
            rows = conn.execute(
                """
                SELECT * FROM meetup_messages
                WHERE meetup_id = ? AND created_at > ?
                ORDER BY created_at, id LIMIT ?
                """,
                (meetup_id, after, MAX_MESSAGES),
            ).fetchall()
        else:
            rows = conn.execute(
                """
                SELECT * FROM (
                    SELECT * FROM meetup_messages WHERE meetup_id = ?
                    ORDER BY created_at DESC, id DESC LIMIT ?
                ) ORDER BY created_at, id
                """,
                (meetup_id, MAX_MESSAGES),
            ).fetchall()
        return [
            Message(r["id"], r["meetup_id"], r["user_id"], r["nickname"], r["body"], r["created_at"])
            for r in rows
        ]
    finally:
        conn.close()


def post_message(meetup_id: str, user_id: str, nickname: str, body: str) -> Message:
    text = " ".join(body.split())
    if not text:
        raise MeetupError("빈 메시지는 보낼 수 없어요.")
    if len(text) > MAX_MESSAGE_CHARS:
        raise MeetupError(f"메시지는 {MAX_MESSAGE_CHARS}자까지예요.")
    conn = _connect()
    try:
        _get(conn, meetup_id)
        member = conn.execute(
            "SELECT 1 FROM meetup_members WHERE meetup_id = ? AND user_id = ?",
            (meetup_id, user_id),
        ).fetchone()
        if member is None:
            raise MeetupError("참여한 사람만 대화할 수 있어요.")
        message_id = uuid4().hex[:16]
        now = _now()
        conn.execute(
            """
            INSERT INTO meetup_messages(id, meetup_id, user_id, nickname, body, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (message_id, meetup_id, user_id, nickname, text, now),
        )
        conn.commit()
        return Message(message_id, meetup_id, user_id, nickname, text, now)
    finally:
        conn.close()


def purge_expired(today: date, keep_days: int = 7) -> int:
    """종료일이 한참 지난 모집 글과 대화를 지운다. 목록에서는 이미 안 보인다."""
    cutoff = date.fromordinal(today.toordinal() - keep_days).isoformat()
    conn = _connect()
    try:
        cursor = conn.execute("DELETE FROM meetups WHERE end_date < ?", (cutoff,))
        conn.commit()
        return cursor.rowcount
    finally:
        conn.close()
