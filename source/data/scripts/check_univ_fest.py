"""대학축제·위치정보 존재 여부 진단"""
import sqlite3
import config

conn = sqlite3.connect(config.DB_PATH)

# 1. 제목에 '축제'+'대학' 계열 키워드가 있는 행사
print("[대학축제 후보 — 제목 검색]")
rows = list(conn.execute(
    "SELECT title, start_date, end_date, source, category FROM events "
    "WHERE (title LIKE '%대학%' OR title LIKE '%대동제%' OR title LIKE '%축전%') "
    "ORDER BY start_date LIMIT 15"
))
for t, s, e, src, cat in rows:
    print(f"  [{cat}/{src}] {t[:40]} ({s}~{e})")
print(f"  → {len(rows)}건" if rows else "  → 0건 (DB에 대학축제 없음)")

# 2. univ20 소스의 축제 카테고리 분포
print("\n[univ20 소스의 카테고리 분포]")
for cat, cnt in conn.execute(
    "SELECT category, COUNT(*) FROM events WHERE source='univ20' GROUP BY category"
):
    print(f"  {cat}: {cnt}건")

# 3. 위치정보 저장 확인
print("\n[위치정보(lat/lng) 저장 상태]")
total, has_coord = conn.execute(
    "SELECT COUNT(*), SUM(CASE WHEN lat IS NOT NULL AND lng IS NOT NULL THEN 1 ELSE 0 END) FROM events"
).fetchone()
print(f"  좌표 보유: {has_coord}/{total} ({has_coord/total:.0%})")

# 컬럼 구조부터 확인 후 안전하게 출력
cols = [r[1] for r in conn.execute("PRAGMA table_info(events)")]
print(f"  events 컬럼: {cols}")
name_col = "location_name" if "location_name" in cols else ("venue" if "venue" in cols else None)
sel = f"title, lat, lng{', ' + name_col if name_col else ''}"
for row in conn.execute(f"SELECT {sel} FROM events WHERE lat IS NOT NULL LIMIT 3"):
    print(f"  예시: {row[0][:25]} → ({row[1]:.4f}, {row[2]:.4f})" + (f" @ {row[3]}" if name_col else ""))

conn.close()