"""manual 소스 동기화 — CSV에 없는 manual 레코드 삭제 (유령 레코드 정리)"""
import sys, os, csv
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

# CSV에 있는 event_id 집합 만들기 (manual.py의 규칙과 동일)
csv_ids = set()
with open("manual_events.csv", encoding="utf-8-sig") as f:
    for row in csv.DictReader(f):
        csv_ids.add(f"manual:{row['title'].strip()}:{row['start_date'].strip()}")

conn = sqlite3.connect(config.DB_PATH)
db_rows = conn.execute("SELECT event_id, title FROM events WHERE source='manual'").fetchall()

ghosts = [(eid, t) for eid, t in db_rows if eid not in csv_ids]
print(f"DB {len(db_rows)}건 / CSV {len(csv_ids)}건 / 유령 {len(ghosts)}건")
for eid, t in ghosts:
    print("  삭제:", t)
    conn.execute("DELETE FROM events WHERE event_id = ?", (eid,))
conn.commit()
conn.close()
print(f"\n정리 완료 — 남은 manual: {len(db_rows) - len(ghosts)}건")