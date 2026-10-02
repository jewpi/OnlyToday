'''Account and opaque-session storage in the persistent service database.'''
import hashlib
import json
import secrets
import sqlite3
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

import config


@dataclass(frozen=True)
class AccountUser:
    id: str
    nickname: str
    profile_image_url: str | None
    provider: str


@dataclass(frozen=True)
class AccountSession:
    access_token: str
    expires_at: datetime
    user: AccountUser


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode('utf-8')).hexdigest()


def _connect() -> sqlite3.Connection:
    path = Path(config.INTERACTION_DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute('PRAGMA journal_mode=WAL')
    conn.execute('PRAGMA busy_timeout=5000')
    conn.execute('PRAGMA foreign_keys=ON')
    conn.executescript(
        '''
        CREATE TABLE IF NOT EXISTS users (
            id TEXT PRIMARY KEY,
            nickname TEXT NOT NULL,
            profile_image_url TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS social_accounts (
            provider TEXT NOT NULL,
            provider_subject TEXT NOT NULL,
            user_id TEXT NOT NULL REFERENCES users(id),
            created_at TEXT NOT NULL,
            PRIMARY KEY(provider, provider_subject)
        );

        CREATE TABLE IF NOT EXISTS auth_sessions (
            token_hash TEXT PRIMARY KEY,
            user_id TEXT NOT NULL REFERENCES users(id),
            provider TEXT NOT NULL,
            created_at TEXT NOT NULL,
            expires_at TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_auth_sessions_user
        ON auth_sessions(user_id, expires_at DESC);

        CREATE TABLE IF NOT EXISTS identity_links (
            anonymous_user_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL REFERENCES users(id),
            linked_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS account_favorites (
            user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            content_id TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY(user_id, content_id)
        );

        CREATE INDEX IF NOT EXISTS idx_account_favorites_user_created
        ON account_favorites(user_id, created_at);
        '''
    )
    # 사용자가 직접 정한 닉네임은 다음 로그인 때 소셜 닉네임으로 덮이지 않는다.
    columns = {row['name'] for row in conn.execute('PRAGMA table_info(users)')}
    if 'nickname_custom' not in columns:
        conn.execute(
            'ALTER TABLE users ADD COLUMN nickname_custom INTEGER NOT NULL DEFAULT 0'
        )
    conn.commit()
    return conn


def create_account_session(
    *,
    provider: str,
    provider_subject: str,
    nickname: str,
    profile_image_url: str | None,
    anonymous_user_id: str | None,
) -> AccountSession:
    now = datetime.now(timezone.utc)
    expires_at = now + timedelta(days=config.AUTH_SESSION_DAYS)
    access_token = secrets.token_urlsafe(32)
    conn = _connect()
    try:
        conn.execute('BEGIN IMMEDIATE')
        account = conn.execute(
            '''
            SELECT u.id
            FROM social_accounts AS a
            JOIN users AS u ON u.id = a.user_id
            WHERE a.provider = ? AND a.provider_subject = ?
            ''',
            (provider, provider_subject),
        ).fetchone()
        if account is None:
            user_id = f'user-{uuid4().hex}'
            conn.execute(
                '''
                INSERT INTO users(id, nickname, profile_image_url, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ''',
                (user_id, nickname, profile_image_url, now.isoformat(), now.isoformat()),
            )
            conn.execute(
                '''
                INSERT INTO social_accounts(
                    provider, provider_subject, user_id, created_at
                ) VALUES (?, ?, ?, ?)
                ''',
                (provider, provider_subject, user_id, now.isoformat()),
            )
        else:
            user_id = account['id']
            conn.execute(
                '''
                UPDATE users
                SET nickname = CASE WHEN nickname_custom = 1 THEN nickname ELSE ? END,
                    profile_image_url = ?, updated_at = ?
                WHERE id = ?
                ''',
                (nickname, profile_image_url, now.isoformat(), user_id),
            )
            nickname = conn.execute(
                'SELECT nickname FROM users WHERE id = ?', (user_id,)
            ).fetchone()['nickname']

        _link_anonymous_history(conn, anonymous_user_id, user_id, now)
        conn.execute(
            'DELETE FROM auth_sessions WHERE expires_at <= ?',
            (now.isoformat(),),
        )
        conn.execute(
            '''
            INSERT INTO auth_sessions(
                token_hash, user_id, provider, created_at, expires_at
            ) VALUES (?, ?, ?, ?, ?)
            ''',
            (
                _token_hash(access_token),
                user_id,
                provider,
                now.isoformat(),
                expires_at.isoformat(),
            ),
        )
        conn.commit()
        return AccountSession(
            access_token=access_token,
            expires_at=expires_at,
            user=AccountUser(user_id, nickname, profile_image_url, provider),
        )
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def _link_anonymous_history(
    conn: sqlite3.Connection,
    anonymous_user_id: str | None,
    user_id: str,
    now: datetime,
) -> None:
    if not anonymous_user_id:
        return
    existing = conn.execute(
        'SELECT user_id FROM identity_links WHERE anonymous_user_id = ?',
        (anonymous_user_id,),
    ).fetchone()
    if existing is not None and existing['user_id'] != user_id:
        # 한 기기의 익명 기록이 서로 다른 두 계정으로 복제되는 것을 막는다.
        return
    if existing is None:
        conn.execute(
            '''
            INSERT INTO identity_links(anonymous_user_id, user_id, linked_at)
            VALUES (?, ?, ?)
            ''',
            (anonymous_user_id, user_id, now.isoformat()),
        )
    interaction_table = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='user_interactions'"
    ).fetchone()
    if interaction_table is not None:
        conn.execute(
            'UPDATE OR IGNORE user_interactions SET user_id = ? WHERE user_id = ?',
            (user_id, anonymous_user_id),
        )


def resolve_session(access_token: str) -> AccountUser | None:
    now = datetime.now(timezone.utc)
    conn = _connect()
    try:
        row = conn.execute(
            '''
            SELECT u.id, u.nickname, u.profile_image_url, s.provider, s.expires_at
            FROM auth_sessions AS s
            JOIN users AS u ON u.id = s.user_id
            WHERE s.token_hash = ?
            ''',
            (_token_hash(access_token),),
        ).fetchone()
        if row is None:
            return None
        try:
            expires_at = datetime.fromisoformat(row['expires_at'])
        except ValueError:
            expires_at = now
        if expires_at <= now:
            conn.execute(
                'DELETE FROM auth_sessions WHERE token_hash = ?',
                (_token_hash(access_token),),
            )
            conn.commit()
            return None
        return AccountUser(
            row['id'],
            row['nickname'],
            row['profile_image_url'],
            row['provider'],
        )
    finally:
        conn.close()


def nickname_is_custom(user_id: str) -> bool:
    conn = _connect()
    try:
        row = conn.execute(
            'SELECT nickname_custom FROM users WHERE id = ?', (user_id,)
        ).fetchone()
        return bool(row and row['nickname_custom'])
    finally:
        conn.close()


def revoke_session(access_token: str) -> bool:
    conn = _connect()
    try:
        cursor = conn.execute(
            'DELETE FROM auth_sessions WHERE token_hash = ?',
            (_token_hash(access_token),),
        )
        conn.commit()
        return cursor.rowcount > 0
    finally:
        conn.close()


def _favorite_rows(conn: sqlite3.Connection, user_id: str) -> list[dict]:
    rows = conn.execute(
        '''
        SELECT payload
        FROM account_favorites
        WHERE user_id = ?
        ORDER BY created_at, content_id
        ''',
        (user_id,),
    ).fetchall()
    return [json.loads(row['payload']) for row in rows]


def list_favorites(user_id: str) -> list[dict]:
    conn = _connect()
    try:
        return _favorite_rows(conn, user_id)
    finally:
        conn.close()


def upsert_favorite(user_id: str, item: dict) -> None:
    now = datetime.now(timezone.utc).isoformat()
    payload = json.dumps(item, ensure_ascii=False, separators=(',', ':'))
    conn = _connect()
    try:
        conn.execute(
            '''
            INSERT INTO account_favorites(
                user_id, content_id, payload, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(user_id, content_id) DO UPDATE SET
                payload = excluded.payload,
                updated_at = excluded.updated_at
            ''',
            (user_id, item['id'], payload, now, now),
        )
        conn.commit()
    finally:
        conn.close()


def delete_favorite(user_id: str, content_id: str) -> bool:
    conn = _connect()
    try:
        cursor = conn.execute(
            'DELETE FROM account_favorites WHERE user_id = ? AND content_id = ?',
            (user_id, content_id),
        )
        conn.commit()
        return cursor.rowcount > 0
    finally:
        conn.close()


def sync_favorites(
    user_id: str,
    items: list[dict],
    removed_ids: list[str],
) -> list[dict]:
    """Merge local additions and explicit removals into an account atomically."""
    now = datetime.now(timezone.utc)
    removed = set(removed_ids)
    conn = _connect()
    try:
        conn.execute('BEGIN IMMEDIATE')
        if removed:
            conn.executemany(
                'DELETE FROM account_favorites WHERE user_id = ? AND content_id = ?',
                [(user_id, content_id) for content_id in removed],
            )
        for index, item in enumerate(items):
            if item['id'] in removed:
                continue
            payload = json.dumps(item, ensure_ascii=False, separators=(',', ':'))
            item_time = (now + timedelta(microseconds=index)).isoformat()
            conn.execute(
                '''
                INSERT INTO account_favorites(
                    user_id, content_id, payload, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id, content_id) DO UPDATE SET
                    payload = excluded.payload,
                    updated_at = excluded.updated_at
                ''',
                (user_id, item['id'], payload, item_time, item_time),
            )
        result = _favorite_rows(conn, user_id)
        conn.commit()
        return result
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def reachable() -> bool:
    try:
        conn = _connect()
        try:
            conn.execute('SELECT 1 FROM users LIMIT 1').fetchone()
        finally:
            conn.close()
        return True
    except (OSError, sqlite3.Error):
        return False
