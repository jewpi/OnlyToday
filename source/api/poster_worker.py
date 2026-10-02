"""Bounded background job for missing original posters, never an API request hook."""
import argparse
import json
import sqlite3
import time
from dataclasses import dataclass
from datetime import timedelta

import config
import db
import generated_posters
import poster_generator
import worker_status
import pinned
import service


@dataclass(frozen=True)
class Candidate:
    content_id: str
    title: str
    category: str
    place: str = ""


def candidates() -> list[Candidate]:
    today = service.today_kst()
    conn = db.open_conn()
    try:
        rows = conn.execute(
            """SELECT event_id, title, category, payload FROM events
            WHERE end_date >= ?
              AND (json_extract(payload, '$.image_url') IS NULL
                   OR trim(json_extract(payload, '$.image_url')) = '')
              AND (json_extract(payload, '$.booking_info') IS NULL
                   OR json_extract(payload, '$.booking_info') != '공연완료')
            ORDER BY CASE WHEN end_date = ? THEN 0
                          WHEN start_date = ? THEN 1 ELSE 2 END,
                     end_date, event_id""",
            (today.isoformat(), today.isoformat(), today.isoformat()),
        ).fetchall()
        found = []
        for row in rows:
            payload = json.loads(row["payload"])
            found.append(Candidate(
                row["event_id"], row["title"], row["category"],
                payload.get("location_name") or "",
            ))

        if db.table_exists(conn, "astro_events"):
            astro = conn.execute(
                "SELECT locdate, seq, event FROM astro_events "
                "WHERE locdate BETWEEN ? AND ? ORDER BY locdate, seq",
                (today.isoformat(), (today + timedelta(days=7)).isoformat()),
            ).fetchall()
            found.extend(
                Candidate(f"astro:{row['locdate']}:{row['seq']}", row["event"], "천문")
                for row in astro if service._is_observable(row["event"])
            )

        # 고정 큐레이션 카드는 시연에서 반드시 보여야 하므로 맨 앞에 둔다.
        # 뒤에 두면 이미지 없는 행사 수백 건에 밀려 한 번도 생성되지 않는다.
        curated: list[Candidate] = []
        for entry in pinned.load():
            if (entry.get("image_url") or "").strip():
                continue
            if (entry.get("image_file") or "").strip():
                continue
            if entry.get("generate_poster") is False:
                continue
            if not entry.get("id") or not entry.get("title"):
                continue
            label = "천문" if entry.get("category") == "astronomy" else "자연"
            curated.append(Candidate(
                str(entry["id"]), str(entry["title"]), label, str(entry.get("place") or ""),
            ))
        return curated + found
    finally:
        conn.close()


def run_once(*, dry_run: bool = False) -> tuple[int, int]:
    if not config.GMS_API_KEY and not dry_run:
        print("poster-worker: GMS_API_KEY 없음, 생성 비활성", flush=True)
        worker_status.report(
            worker_status.POSTER, key_configured=False, note="GMS_API_KEY 없음"
        )
        return 0, 0
    try:
        pending = candidates()
    except (OSError, sqlite3.Error, ValueError) as error:
        print(f"poster-worker: 행사 DB를 읽을 수 없음 ({type(error).__name__})", flush=True)
        worker_status.report(
            worker_status.POSTER,
            key_configured=True,
            note=f"행사 DB 읽기 실패 ({type(error).__name__})",
        )
        return 0, 0

    attempted = generated = 0
    last_error: str | None = None
    for item in pending:
        if attempted >= config.POSTER_MAX_PER_RUN:
            break
        if generated_posters.cached(item.content_id, item.title):
            continue
        if dry_run:
            print(f"{item.content_id}: {item.title} ({item.category})", flush=True)
            attempted += 1
            continue
        if not generated_posters.reserve_attempt(item.content_id, item.title):
            continue
        attempted += 1
        try:
            image = poster_generator.generate(item.title, item.category, item.place)
            generated_posters.save(
                item.content_id, item.title, image, config.GMS_IMAGE_MODEL
            )
            generated += 1
            print(f"poster-worker: 저장 완료 {item.content_id}", flush=True)
        except poster_generator.PosterGenerationError as error:
            last_error = f"{item.content_id}: {error}"
            print(
                f"poster-worker: {item.content_id} 생성 실패 ({error})", flush=True
            )
            # 키 또는 프로젝트 설정이 잘못되면 연속 호출로 비용·오류를 늘리지 않는다.
            if (
                error.status_code is None
                or error.status_code in (401, 403, 429)
                or error.status_code >= 500
            ):
                break
        except (OSError, sqlite3.Error, ValueError) as error:
            print(
                f"poster-worker: {item.content_id} 저장 실패 ({type(error).__name__})",
                flush=True,
            )
    print(
        f"poster-worker: 후보 {len(pending)}건, 시도 {attempted}건, 생성 {generated}건",
        flush=True,
    )
    if not dry_run:
        worker_status.report(
            worker_status.POSTER,
            key_configured=True,
            candidates=len(pending),
            attempted=attempted,
            generated=generated,
            note=last_error,
        )
    return attempted, generated


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate cached Gemini fallback posters")
    parser.add_argument("--once", action="store_true", help="run one bounded cycle")
    parser.add_argument("--dry-run", action="store_true", help="show candidates, no API calls")
    args = parser.parse_args()
    if args.dry_run or args.once:
        run_once(dry_run=args.dry_run)
        return
    while True:
        run_once()
        time.sleep(config.POSTER_WORKER_INTERVAL_SECONDS)


if __name__ == "__main__":
    main()
