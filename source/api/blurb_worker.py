"""오늘 홈에 오를 콘텐츠의 한 줄 소개를 미리 만드는 제한된 배치. 요청 훅이 아니다.

사실 카드는 수집 payload 에서 만들고, KOPIS 공연은 상세 API 로 출연·러닝타임·
관람연령·가격을 보강한다(수집기는 줄거리만 저장한다). 소개가 없는 콘텐츠도
이 필드들로 특징을 잡을 수 있다.
"""
import argparse
import html
import json
import re
import sqlite3
import time
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from urllib.error import URLError
from urllib.request import urlopen

import blurb_generator
import config
import content_blurbs
import db
import mapping
import service
import worker_status

KOPIS_DETAIL_URL = "http://www.kopis.or.kr/openApi/restful/pblprfr/{mt20id}?service={key}"
KOPIS_DELAY_SECONDS = 0.3
_TAGS = re.compile(r"<[^>]+>")


@dataclass
class Candidate:
    content_id: str
    title: str
    facts: dict = field(default_factory=dict)


def strip_html(text: str | None) -> str:
    if not text:
        return ""
    unescaped = html.unescape(html.unescape(str(text)))
    return " ".join(_TAGS.sub(" ", unescaped).split())


def facts_from_payload(row, payload: dict) -> dict:
    tags = payload.get("tags") or []
    if not isinstance(tags, list):
        tags = []
    raw = payload.get("raw_data") or {}
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except ValueError:
            raw = {}
    if not isinstance(raw, dict):
        raw = {}
    app_category = mapping.to_app_category(row["category"], tags)
    facts = {
        "title": row["title"],
        "genre": raw.get("genrenm") or ", ".join(str(tag) for tag in tags[:4]) or None,
        "category": mapping.APP_CATEGORY_LABELS.get(app_category, row["category"]),
        "venue": payload.get("location_name") or raw.get("fcltynm") or raw.get("place"),
        "area": raw.get("area") or payload.get("address"),
        "price": payload.get("price") or None,
        "period": (
            f"{row['start_date']} ~ {row['end_date']}"
            if row["start_date"] != row["end_date"] else f"{row['start_date']} 하루"
        ),
        "description": strip_html(
            payload.get("description") or payload.get("summary")
            or raw.get("sty") or raw.get("overview") or raw.get("DESCRIPTION")
        )[:600] or None,
    }
    if row["source"] == "kopis":
        facts["_mt20id"] = raw.get("mt20id")
        # 수집기가 상세를 이미 봤다면 그 값을 쓴다. 없을 때만 워커가 조회한다.
        for source_key, key in (
            ("prfcast", "cast"), ("prfruntime", "runtime"),
            ("prfage", "age"), ("pcseguidance", "price"), ("dtguidance", "schedule"),
        ):
            if raw.get(source_key):
                facts[key] = raw[source_key]
    return {key: value for key, value in facts.items() if value not in (None, "", [])}


def kopis_details(mt20id: str) -> dict:
    """KOPIS 상세 응답에서 사실 카드에 쓸 필드만 뽑는다. 실패는 빈 dict."""
    if not (mt20id and config.KOPIS_API_KEY):
        return {}
    url = KOPIS_DETAIL_URL.format(mt20id=mt20id, key=config.KOPIS_API_KEY)
    try:
        with urlopen(url, timeout=8) as response:
            root = ET.fromstring(response.read())
    except (URLError, TimeoutError, ET.ParseError, OSError):
        return {}
    node = root.find(".//db")
    if node is None:
        return {}
    picked = {}
    for source_key, key in (
        ("prfcast", "cast"), ("prfcrew", "crew"), ("prfruntime", "runtime"),
        ("prfage", "age"), ("pcseguidance", "price"), ("dtguidance", "schedule"),
        ("sty", "description"), ("genrenm", "genre"),
    ):
        value = " ".join((node.findtext(source_key) or "").split())
        if value and value != "-":
            picked[key] = value[:600]
    return picked


def candidates(limit: int, content_ids: list[str] | None = None) -> list[Candidate]:
    """오늘 종료·오늘 시작 콘텐츠부터. 홈의 '오늘만!'·'오늘부터!' 후보와 같다.

    `content_ids` 를 주면 그 콘텐츠만 (운영에서 특정 카드를 바로 채울 때).
    """
    today = service.today_kst().isoformat()
    conn = db.open_conn()
    try:
        if content_ids:
            marks = ",".join("?" for _ in content_ids)
            rows = conn.execute(
                f"""SELECT event_id, title, category, source, start_date, end_date, payload
                    FROM events WHERE event_id IN ({marks}) LIMIT ?""",
                [*content_ids, limit],
            ).fetchall()
        else:
            rows = conn.execute(
                """SELECT event_id, title, category, source, start_date, end_date, payload
                   FROM events
                   WHERE start_date <= ? AND end_date >= ?
                     AND (end_date = ? OR start_date = ?)
                     AND (json_extract(payload, '$.booking_info') IS NULL
                          OR json_extract(payload, '$.booking_info') != '공연완료')
                   ORDER BY CASE WHEN end_date = ? THEN 0 ELSE 1 END, event_id
                   LIMIT ?""",
                (today, today, today, today, today, limit),
            ).fetchall()
    finally:
        conn.close()
    found = []
    for row in rows:
        try:
            payload = json.loads(row["payload"] or "{}")
        except ValueError:
            payload = {}
        found.append(Candidate(row["event_id"], row["title"], facts_from_payload(row, payload)))
    return found


def enrich(candidate: Candidate) -> None:
    mt20id = candidate.facts.pop("_mt20id", None)
    if mt20id and not {"cast", "runtime", "price"} & candidate.facts.keys():
        details = kopis_details(mt20id)
        if details:
            for key, value in details.items():
                candidate.facts.setdefault(key, value)
            time.sleep(KOPIS_DELAY_SECONDS)


def run_once(
    *,
    dry_run: bool = False,
    limit: int | None = None,
    content_ids: list[str] | None = None,
) -> tuple[int, int]:
    limit = limit or config.BLURB_MAX_PER_RUN
    if not config.GMS_API_KEY and not dry_run:
        print("blurb-worker: GMS_API_KEY 없음, 생성 비활성", flush=True)
        worker_status.report(
            worker_status.BLURB, key_configured=False, note="GMS_API_KEY 없음"
        )
        return 0, 0
    try:
        pending = candidates(limit * 2, content_ids)
    except (OSError, sqlite3.Error, ValueError) as error:
        print(f"blurb-worker: 행사 DB를 읽을 수 없음 ({type(error).__name__})", flush=True)
        worker_status.report(
            worker_status.BLURB,
            key_configured=True,
            note=f"행사 DB 읽기 실패 ({type(error).__name__})",
        )
        return 0, 0

    attempted = generated = 0
    last_error: str | None = None
    for item in pending:
        if attempted >= limit:
            break
        if content_blurbs.cached(item.content_id, item.title):
            continue
        if dry_run:
            enrich(item)
            print(f"--- {item.content_id}\n{blurb_generator.facts_text(item.facts)}", flush=True)
            attempted += 1
            continue
        if not content_blurbs.reserve_attempt(item.content_id, item.title):
            continue
        attempted += 1
        enrich(item)
        try:
            blurb = blurb_generator.generate(item.facts)
            content_blurbs.save(
                item.content_id, item.title, blurb, item.facts, config.GMS_TEXT_MODEL
            )
            generated += 1
            print(f"blurb-worker: {item.content_id} | {blurb}", flush=True)
        except blurb_generator.BlurbGenerationError as error:
            last_error = f"{item.content_id}: {error}"
            print(f"blurb-worker: {item.content_id} 생성 실패 ({error})", flush=True)
            # 키·프로젝트 설정 오류나 한도 초과면 연속 호출로 비용을 늘리지 않는다.
            if (
                error.status_code is not None
                and (error.status_code in (401, 403, 429) or error.status_code >= 500)
            ):
                break
        except (OSError, sqlite3.Error, ValueError) as error:
            print(
                f"blurb-worker: {item.content_id} 저장 실패 ({type(error).__name__})",
                flush=True,
            )
    print(
        f"blurb-worker: 후보 {len(pending)}건, 시도 {attempted}건, 생성 {generated}건",
        flush=True,
    )
    if not dry_run:
        worker_status.report(
            worker_status.BLURB,
            key_configured=True,
            candidates=len(pending),
            attempted=attempted,
            generated=generated,
            note=last_error,
        )
    return attempted, generated


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate cached one-line content blurbs")
    parser.add_argument("--once", action="store_true", help="run one bounded cycle")
    parser.add_argument("--dry-run", action="store_true", help="print fact cards, no API calls")
    parser.add_argument("--limit", type=int, default=None, help="max attempts this run")
    parser.add_argument(
        "--content-ids", default="",
        help="comma-separated event ids to generate for, instead of today's pool",
    )
    args = parser.parse_args()
    ids = [value.strip() for value in args.content_ids.split(",") if value.strip()]
    if args.dry_run or args.once or ids:
        run_once(dry_run=args.dry_run, limit=args.limit, content_ids=ids or None)
        return
    while True:
        run_once()
        time.sleep(config.BLURB_WORKER_INTERVAL_SECONDS)


if __name__ == "__main__":
    main()
