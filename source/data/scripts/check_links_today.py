"""오늘 종료(오늘만!) 행사의 source_url 목록 — 링크 실물 검증용"""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

today = config.today_kst().isoformat()
conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute(
    "SELECT source, title, payload FROM events WHERE end_date = ? ORDER BY source, title", (today,)
).fetchall()
print(f"오늘만! {today} — {len(rows)}건\n")
for src, title, p in rows:
    url = json.loads(p).get("source_url")
    print(f"[{src}] {title[:35]}\n    {url}")
conn.close()