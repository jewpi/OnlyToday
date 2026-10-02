"""
파이프라인 진입점.  실행: python main.py
소스가 늘면 COLLECTORS에 추가만 하면 된다.
"""
from collections import Counter
from datetime import datetime, date
from scripts.check_duplicates import mark_duplicates    # 파일 상단 import에 추가

import config
from collectors.astro import fetch_astro_events
from collectors.culture_exhibit import CultureExhibitCollector
from collectors.kopis import KopisCollector
from collectors.tourapi import TourApiFestivalCollector
from enrichers.geocoder import print_stats
from enrichers.link_scheme import print_stats as print_link_stats
from schemas.event import QuarantinedEvent
from storage import db
from validators.validate import validate_business_rules
from collectors.univ20 import Univ20Collector
from collectors.manual import ManualCollector
from scripts.check_duplicates import mark_duplicates   # 함수로 리팩토링 필요

COLLECTORS = [
    TourApiFestivalCollector(),
    KopisCollector(),
    CultureExhibitCollector(),
    Univ20Collector(),
    ManualCollector(),
]


def run() -> None:
    print("=== 오늘만 수집 파이프라인 ===")
    print("[키 상태]")
    config.check_keys()

    conn = db.get_conn()

    for collector in COLLECTORS:
        started = datetime.now()
        print(f"\n[{collector.source_name}] 수집 시작...")

        try:
            events, failed = collector.collect()
        except Exception as e:
            print(f"  수집 자체가 실패: {e}")
            db.log_collection(conn, collector.source_name, started, 0, 0, note=str(e))
            continue

        # ── 실패 건 → quarantine 격리 ──
        quarantined = [
            QuarantinedEvent(
                source=collector.source_name,
                raw_data=f["raw"] if isinstance(f.get("raw"), dict) else {"raw": str(f.get("raw"))},
                missing_fields=[],
                quarantined_at=datetime.now(),
                reason=f["error"][:200],
            )
            for f in failed
        ]
        # 반환값은 '새로' 격리된 건수다. 매일 돌면 같은 불량 레코드가 다시
        # 걸리는데, 지문으로 중복을 무시하므로 대개 0 이 된다.
        newly_quarantined = db.insert_quarantine(conn, quarantined) if quarantined else 0

        # ── 경고 유형별 집계 ──
        warn_types = Counter()
        for ev in events:
            for w in validate_business_rules(ev):
                warn_types[w.split("(")[0].strip()] += 1
        warn_str = ", ".join(f"{k} {v}건" for k, v in warn_types.most_common(3))

        db.upsert_events(conn, events)
        db.log_collection(conn, collector.source_name, started, len(events), len(failed))
        print(f"  성공 {len(events)}건 / 실패 {len(failed)}건 "
              f"(격리 신규 {newly_quarantined}건) 저장 완료")
        if warn_str:
            print(f"  경고 분포: {warn_str}")

    # ── 천문현상: 루프 밖, 1회만 ──
    # date.today() 를 쓰면 안 된다. 서버가 UTC 라 KST 09:00 이전에는 어제가
    # 오늘로 잡히고, 월말에는 '이번 달' 조회가 한 달 밀린다.
    today = config.today_kst()
    try:
        astro = fetch_astro_events(today.year, today.month)
        ny, nm = (today.year, today.month + 1) if today.month < 12 else (today.year + 1, 1)
        astro += fetch_astro_events(ny, nm)
        db.upsert_astro_events(conn, astro)
        print(f"\n[astro] 천문현상 {len(astro)}건 저장 (이번 달+다음 달)")
    except Exception as e:
        print(f"\n[astro] 수집 실패: {e}")

    # ── 날씨 판정 배치 ──
    # 수집 바로 뒤에 돌린다. 새로 들어온 행사가 판정 없이 남으면
    # '혹시 오늘?' 섹션에서 그냥 빠진다.
    try:
        from enrichers.weather import verdict
        from enrichers.weather.openweather import OpenWeatherProvider
        print()
        verdict.build(conn, OpenWeatherProvider())
    except Exception as e:
        print(f"\n[weather_verdict] 판정 실패: {type(e).__name__}: {e}")

    # ── 소스 간 중복 마킹 ──
    try:
        n_dup = mark_duplicates(conn)
        print(f"[dedup] 소스 간 중복 후보 {n_dup}건 그룹 마킹")
    except Exception as e:
        print(f"[dedup] 마킹 실패: {type(e).__name__}: {e}")

    print_stats()
    print_link_stats()
    conn.close()
    print("\n완료.")


if __name__ == "__main__":
    run()