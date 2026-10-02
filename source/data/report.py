"""
품질 지표 리포트 — 파이프라인의 성적표
실행: python report.py
"""
import sqlite3
from datetime import date

import config

conn = sqlite3.connect(config.DB_PATH)
today = date.today().isoformat()

print("=" * 60)
print(f"   오늘만 파이프라인 품질 리포트  ({today})")
print("=" * 60)

# 1. 소스별 수집 품질 (최근 실행 기준)
print("\n[1] 소스별 수집 품질 (최근 실행 기준)")
print(f"{'소스':<18}{'성공':>7}{'실패':>7}{'격리율':>8}")
for src, ok, fail in conn.execute(
    "SELECT source, success_cnt, failed_cnt FROM collect_log "
    "WHERE id IN (SELECT MAX(id) FROM collect_log GROUP BY source)"
):
    rate = fail / (ok + fail) * 100 if (ok + fail) else 0
    print(f"{src:<18}{ok:>7}{fail:>7}{rate:>7.1f}%")

# 2. 필드 채움률 (Tier 2~3 품질)
print("\n[2] 주요 필드 채움률")
total = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]
for f in ("description", "operating_hours", "price", "booking_info", "contact", "image_url"):
    n = conn.execute(
        f"SELECT COUNT(*) FROM events WHERE json_extract(payload,'$.{f}') IS NOT NULL"
    ).fetchone()[0]
    bar = "█" * int(n / total * 20)
    print(f"   {f:<16}{n:>6}/{total}  {n/total:>5.0%}  {bar}")

# 3. 서비스 재고 (오늘 기준)
print("\n[3] 오늘의 서비스 재고")
for label, cond in [
    ("오늘 시작", "start_date = ?"),
    ("오늘 종료 (오늘만!)", "end_date = ?"),
    ("D-1~3 (오늘만? 후보)", "end_date BETWEEN date(?, '+1 day') AND date(?, '+3 day')"),
    ("진행 중 전체", "start_date <= ? AND end_date >= ?"),
]:
    params = [today] * cond.count("?")
    n = conn.execute(f"SELECT COUNT(*) FROM events WHERE {cond}", params).fetchone()[0]
    print(f"   {label:<22}{n:>6}건")

# 4. 수집 이력 (최근 10회)
print("\n[4] 최근 수집 이력 (collect_log)")
for src, at, ok, fail in conn.execute(
    "SELECT source, started_at, success_cnt, failed_cnt FROM collect_log "
    "ORDER BY id DESC LIMIT 10"
):
    print(f"   {at[:16]}  {src:<18} 성공 {ok:>5} / 실패 {fail}")

# 5. 지오코딩 캐시 현황
print("\n[5] 지오코딩 캐시")
n, hits = conn.execute("SELECT COUNT(*), COALESCE(SUM(hit_count),0) FROM geocode_cache").fetchone()
fails = conn.execute("SELECT COUNT(*) FROM geocode_cache WHERE lat IS NULL").fetchone()[0]
print(f"   캐시 엔트리 {n}건 (실패 캐시 {fails}건 포함) / 누적 적중 {hits}회")

conn.close()