"""Persist and serve one AI illustration per content title, independent of users."""
import hashlib
import os
import re
import sqlite3
import tempfile
from datetime import datetime, timedelta
from pathlib import Path

import config

_SAFE_FILENAME = re.compile(r"^[0-9a-f]{64}\.jpg$")


def title_digest(title: str) -> str:
    return hashlib.sha256(title.encode("utf-8")).hexdigest()


def _connect() -> sqlite3.Connection:
    db_path = Path(config.INTERACTION_DB_PATH)
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(db_path, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS generated_posters (
            content_id TEXT PRIMARY KEY,
            title_digest TEXT NOT NULL,
            filename TEXT NOT NULL,
            model TEXT NOT NULL,
            generated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS poster_generation_attempts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content_id TEXT NOT NULL,
            title_digest TEXT NOT NULL,
            attempted_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_poster_attempts_time
            ON poster_generation_attempts(attempted_at);
        CREATE INDEX IF NOT EXISTS idx_poster_attempts_content
            ON poster_generation_attempts(content_id, title_digest, attempted_at);
        """
    )
    conn.commit()
    return conn


def cached(content_id: str, title: str) -> bool:
    conn = _connect()
    try:
        row = conn.execute(
            "SELECT title_digest, filename FROM generated_posters WHERE content_id = ?",
            (content_id,),
        ).fetchone()
        return bool(
            row
            and row["title_digest"] == title_digest(title)
            and image_path(row["filename"]) is not None
        )
    finally:
        conn.close()


def reserve_attempt(content_id: str, title: str) -> bool:
    """Atomically enforce daily spending cap and six-hour retry gap."""
    if config.POSTER_MAX_PER_DAY <= 0:
        return False
    now = datetime.now(config.KST)
    digest = title_digest(title)
    conn = _connect()
    try:
        conn.execute("BEGIN IMMEDIATE")
        used = conn.execute(
            "SELECT COUNT(*) FROM poster_generation_attempts "
            "WHERE substr(attempted_at, 1, 10) = ?",
            (now.date().isoformat(),),
        ).fetchone()[0]
        recent = conn.execute(
            "SELECT 1 FROM poster_generation_attempts "
            "WHERE content_id = ? AND title_digest = ? AND attempted_at >= ?",
            (content_id, digest, (now - timedelta(hours=6)).isoformat()),
        ).fetchone()
        if used >= config.POSTER_MAX_PER_DAY or recent:
            conn.rollback()
            return False
        conn.execute(
            "INSERT INTO poster_generation_attempts(content_id, title_digest, attempted_at) "
            "VALUES (?, ?, ?)",
            (content_id, digest, now.isoformat()),
        )
        conn.commit()
        return True
    finally:
        conn.close()


def save(content_id: str, title: str, image: bytes, model: str) -> str:
    """Write image atomically before publishing its metadata to the API."""
    if not image.startswith(b"\xff\xd8\xff") or len(image) > 10 * 1024 * 1024:
        raise ValueError("Generated image is not a valid-sized JPEG")
    digest = title_digest(title)
    filename = hashlib.sha256(
        f"{content_id}\0{digest}\0{model}".encode("utf-8")
    ).hexdigest() + ".jpg"
    directory = Path(config.POSTER_IMAGE_DIR)
    directory.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=directory, suffix=".tmp", delete=False) as temp:
        temp.write(image)
        temporary = Path(temp.name)
    try:
        os.replace(temporary, directory / filename)
    finally:
        temporary.unlink(missing_ok=True)

    conn = _connect()
    try:
        conn.execute(
            """INSERT INTO generated_posters(
                content_id, title_digest, filename, model, generated_at
            ) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(content_id) DO UPDATE SET
                title_digest=excluded.title_digest,
                filename=excluded.filename,
                model=excluded.model,
                generated_at=excluded.generated_at""",
            (content_id, digest, filename, model, datetime.now(config.KST).isoformat()),
        )
        conn.commit()
    finally:
        conn.close()
    return filename


def image_path(filename: str) -> Path | None:
    if not _SAFE_FILENAME.fullmatch(filename):
        return None
    path = Path(config.POSTER_IMAGE_DIR) / filename
    return path if path.is_file() else None


def apply_to_sections(sections) -> None:
    """Fill missing source posters with saved illustrations; original URLs win."""
    items = [
        item for group in (sections.only_today, sections.from_today, sections.maybe_today)
        for item in group if not (item.image_url or "").strip()
    ]
    if not items:
        return
    conn = _connect()
    try:
        for start in range(0, len(items), 800):
            chunk = items[start:start + 800]
            marks = ",".join("?" for _ in chunk)
            found = conn.execute(
                f"SELECT content_id, title_digest, filename FROM generated_posters "
                f"WHERE content_id IN ({marks})",
                [item.id for item in chunk],
            ).fetchall()
            rows = {row["content_id"]: row for row in found}
            for item in chunk:
                row = rows.get(item.id)
                if not row or row["title_digest"] != title_digest(item.title):
                    continue
                if image_path(row["filename"]) is None:
                    continue
                item.image_url = (
                    f"{config.PUBLIC_BASE_URL}/api/v1/generated-posters/{row['filename']}"
                )
                item.is_ai_generated = True
    finally:
        conn.close()


def count() -> int:
    """저장된 생성 포스터 수. health 진단용."""
    conn = _connect()
    try:
        return conn.execute("SELECT COUNT(*) FROM generated_posters").fetchone()[0]
    finally:
        conn.close()
