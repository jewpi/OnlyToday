"""
'오늘만' 서비스 데모 — DB에 수집된 실데이터로 핵심 기능의 오늘 결과를 출력
실행: python demo_today.py

섹션 구성:
  [오늘부터!]    오늘 시작하는 행사
  [오늘만!]      오늘이 공식 마지막인 행사
  [오늘만?]      종료 임박 야외 행사 중 날씨 판정으로 '실질 마지막' 승격
  [오늘 밤 하늘] 전국 공통 천문현상 (없으면 이번 주 예정 폴백)
  수집 현황 요약 (카테고리별/소스별)
"""
import sqlite3
from datetime import date, timedelta

import config
from enrichers.weather.openweather import OpenWeatherProvider
from enrichers.weather.judge import judge_last_chance, is_outdoor

conn = sqlite3.connect(config.DB_PATH)
today = date.today()

print("=" * 55)
print("   오늘만 (Only Today)")
print("   놓치면 끝나는 콘텐츠, 오늘 알려드립니다")
print(f"   기준일: {today} | 데이터: TourAPI · KOPIS · 문화데이터광장")
print("=" * 55)

# ── 오늘부터! : 오늘 시작하는 2일 이상 행사 (당일치기는 '오늘만!'으로) ──
rows = list(conn.execute(
    "SELECT title, start_date, end_date, category FROM events "
    "WHERE start_date = ? AND end_date > ? "
    "ORDER BY category, title",
    (today.isoformat(), today.isoformat()),
))
print(f"\n[오늘부터!] 오늘 시작하는 행사 — {len(rows)}건")
for title, s, e, cat in rows:
    print(f"   [{cat}] {title[:45]}  ({s} ~ {e})")

# ── 오늘만! : 오늘이 마지막인 모든 행사 (당일치기 포함, 전량 출력) ──
rows = list(conn.execute(
    "SELECT title, start_date, end_date, category, "
    "       json_extract(payload, '$.booking_info') AS binfo "
    "FROM events "
    "WHERE end_date = ? "
    "  AND (json_extract(payload, '$.booking_info') IS NULL "
    "       OR json_extract(payload, '$.booking_info') != '공연완료') "
    "ORDER BY category, title",
    (today.isoformat(),),
))
print(f"\n[오늘만!] 오늘이 마지막 기회인 행사 — {len(rows)}건")
for title, s, e, cat, binfo in rows:
    if s == e:
        oneday = " ·당일경기" if cat == "스포츠" else " ·당일공연"
    else:
        oneday = ""
    
    print(f"   [{cat}] {title[:45]}  (D-DAY, {s}부터{oneday})")

# ── 오늘만? : 날씨 판정으로 '실질 마지막' 승격 ──────────
d1 = (today + timedelta(days=1)).isoformat()
d3 = (today + timedelta(days=3)).isoformat()
rows = list(conn.execute(
    "SELECT title, end_date, category, lat, lng FROM events "
    "WHERE end_date BETWEEN ? AND ? ORDER BY end_date",
    (d1, d3),
))
outdoor = [r for r in rows if is_outdoor(r[2])]
provider = OpenWeatherProvider()

promoted = []
for title, e, cat, lat, lng in outdoor:
    last, reason = judge_last_chance(cat, lat, lng, date.fromisoformat(e), provider)
    if last:
        promoted.append((title, e, reason))

print(f"\n[오늘만?] 종료 임박(D-1~D-3) {len(rows)}건 중 야외 {len(outdoor)}건 날씨 판정")
print(f"   → 오늘이 실질 마지막: {len(promoted)}건")
for title, e, reason in promoted[:10]:
    print(f"   ★ {title} (~{e})")
    print(f"      사유: {reason}")
if not promoted:
    print("   (오늘은 승격 대상 없음 — 남은 기간 야외 관람 조건 양호)")

# ── 오늘 밤 하늘 : 전국 공통 천문현상 ─────────────────
rows = list(conn.execute(
    "SELECT event_time, event FROM astro_events WHERE locdate = ? ORDER BY event_time",
    (today.isoformat(),),
))
week_rows = list(conn.execute(
    "SELECT locdate, event_time, event FROM astro_events "
    "WHERE locdate > ? AND locdate <= ? ORDER BY locdate, event_time",
    (today.isoformat(), (today + timedelta(days=7)).isoformat()),
))
print(f"\n[오늘 밤 하늘] 천문현상 — {len(rows)}건")
for t, ev in rows:
    print(f"   {t or '--:--'} | {ev}")
if not rows and week_rows:
    print("   오늘은 없음 → 이번 주 예정:")
    for d, t, ev in week_rows[:3]:
        print(f"   {d} {t or '--:--'} | {ev}")

# ── 수집 현황 요약 ────────────────────────────────────
total = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]
active = conn.execute(
    "SELECT COUNT(*) FROM events WHERE end_date >= ?", (today.isoformat(),)
).fetchone()[0]
print(f"\n{'─' * 55}")
print(f"수집 데이터 총 {total}건 | 진행 중/예정 {active}건 | 종료 {total - active}건")

print("\n[진행 중/예정 — 카테고리별]")
for cat, cnt in conn.execute(
    "SELECT category, COUNT(*) FROM events WHERE end_date >= ? "
    "GROUP BY category ORDER BY 2 DESC",
    (today.isoformat(),),
):
    print(f"   {cat}: {cnt}건")

print("\n[소스별]")
for src, cnt in conn.execute(
    "SELECT source, COUNT(*) FROM events GROUP BY source ORDER BY 2 DESC"
):
    print(f"   {src}: {cnt}건")

conn.close()