"""콘텐츠별 한 줄 소개를 저장하고 추천 이유 앞에 붙인다.

생성 포스터와 같은 구조다. 사용자와 무관하게 콘텐츠당 하나를 워커가 미리 만들어
두고, API 요청 경로는 저장된 문구를 읽어 붙이기만 한다.
"""
import hashlib
import json
import re
import sqlite3
from datetime import datetime, timedelta
from pathlib import Path

import config
import mapping
from service import _josa, format_distance

_QUOTED = re.compile(r"'(.+?)'")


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
        CREATE TABLE IF NOT EXISTS content_blurbs (
            content_id TEXT PRIMARY KEY,
            title_digest TEXT NOT NULL,
            blurb TEXT NOT NULL,
            facts_json TEXT NOT NULL,
            model TEXT NOT NULL,
            generated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS blurb_attempts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            content_id TEXT NOT NULL,
            title_digest TEXT NOT NULL,
            attempted_at TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_blurb_attempts_time
            ON blurb_attempts(attempted_at);
        CREATE INDEX IF NOT EXISTS idx_blurb_attempts_content
            ON blurb_attempts(content_id, title_digest, attempted_at);
        """
    )
    conn.commit()
    return conn


def cached(content_id: str, title: str) -> bool:
    conn = _connect()
    try:
        row = conn.execute(
            "SELECT title_digest FROM content_blurbs WHERE content_id = ?",
            (content_id,),
        ).fetchone()
        return bool(row and row["title_digest"] == title_digest(title))
    finally:
        conn.close()


def reserve_attempt(content_id: str, title: str) -> bool:
    """하루 호출 상한과 24시간 재시도 간격을 원자적으로 지킨다."""
    if config.BLURB_MAX_PER_DAY <= 0:
        return False
    now = datetime.now(config.KST)
    digest = title_digest(title)
    conn = _connect()
    try:
        conn.execute("BEGIN IMMEDIATE")
        used = conn.execute(
            "SELECT COUNT(*) FROM blurb_attempts WHERE substr(attempted_at, 1, 10) = ?",
            (now.date().isoformat(),),
        ).fetchone()[0]
        recent = conn.execute(
            "SELECT 1 FROM blurb_attempts "
            "WHERE content_id = ? AND title_digest = ? AND attempted_at >= ?",
            (content_id, digest, (now - timedelta(hours=24)).isoformat()),
        ).fetchone()
        if used >= config.BLURB_MAX_PER_DAY or recent:
            conn.rollback()
            return False
        conn.execute(
            "INSERT INTO blurb_attempts(content_id, title_digest, attempted_at) "
            "VALUES (?, ?, ?)",
            (content_id, digest, now.isoformat()),
        )
        conn.commit()
        return True
    finally:
        conn.close()


def save(content_id: str, title: str, blurb: str, facts: dict, model: str) -> None:
    conn = _connect()
    try:
        conn.execute(
            """INSERT INTO content_blurbs(
                content_id, title_digest, blurb, facts_json, model, generated_at
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(content_id) DO UPDATE SET
                title_digest=excluded.title_digest,
                blurb=excluded.blurb,
                facts_json=excluded.facts_json,
                model=excluded.model,
                generated_at=excluded.generated_at""",
            (
                content_id,
                title_digest(title),
                blurb,
                json.dumps(facts, ensure_ascii=False),
                model,
                datetime.now(config.KST).isoformat(),
            ),
        )
        conn.commit()
    finally:
        conn.close()


def blurbs_for(items) -> dict[str, str]:
    """(id → 소개) 제목이 바뀐 콘텐츠의 옛 소개는 돌려주지 않는다."""
    items = list(items)
    if not items:
        return {}
    found: dict[str, str] = {}
    conn = _connect()
    try:
        for start in range(0, len(items), 800):
            chunk = items[start:start + 800]
            marks = ",".join("?" for _ in chunk)
            rows = conn.execute(
                f"SELECT content_id, title_digest, blurb FROM content_blurbs "
                f"WHERE content_id IN ({marks})",
                [item.id for item in chunk],
            ).fetchall()
            by_id = {row["content_id"]: row for row in rows}
            for item in chunk:
                row = by_id.get(item.id)
                if row and row["title_digest"] == title_digest(item.title):
                    found[item.id] = row["blurb"]
    finally:
        conn.close()
    return found


def compose(blurb: str, item) -> str:
    """콘텐츠 소개와 사용자 행동 근거를 한 문장으로 잇는다.

    소개는 명사형으로 끝나므로('…피아노 독주회') 근거를 수식어로 앞에 붙이거나
    짧은 절로 뒤에 단다. 설정 관심사 일치('공연을 좋아해요')는 기본 설정에서
    거의 항상 참이라 정보가 없어 넣지 않는다. 시점 문구('오늘 하루만 열려요')는
    카드 배지가 이미 보여주므로 역시 넣지 않는다.
    """
    kind = item.reason_basis_kind
    basis = item.reason_basis or ""
    if kind == "similar":
        found = _QUOTED.search(basis)
        if found:
            anchor = found.group(1)
            return f"최근 본 '{anchor}'{_josa(anchor, '과', '와')} 비슷한 {blurb}"
    if kind == "revisit":
        return f"최근 관심 있게 본 {blurb}"
    if kind == "frequent":
        label = mapping.APP_CATEGORY_LABELS.get(item.category, "")
        if label:
            return f"{blurb}, 요즘 자주 보시는 {label}{_josa(label, '이에요', '예요')}"
    if kind == "nearby" and item.distance_km is not None:
        return f"{blurb}, 여기서 {format_distance(item.distance_km)}"
    return blurb


def apply_to_sections(sections) -> None:
    """저장된 소개가 있는 카드의 이유를 '소개 · 사용자 근거'로 바꾼다.

    날씨 때문에 오늘이 마지막인 카드와 천문 카드는 기존 문구가 더 중요하므로
    건드리지 않는다.
    """
    items = [
        item for group in (sections.only_today, sections.from_today, sections.maybe_today)
        for item in group
        if not item.weather_last_chance and not item.id.startswith("astro:")
    ]
    if not items:
        return
    blurbs = blurbs_for(items)
    for item in items:
        blurb = blurbs.get(item.id)
        if blurb:
            item.reason = compose(blurb, item)


def count() -> int:
    """저장된 한 줄 소개 수. health 진단용."""
    conn = _connect()
    try:
        return conn.execute("SELECT COUNT(*) FROM content_blurbs").fetchone()[0]
    finally:
        conn.close()
