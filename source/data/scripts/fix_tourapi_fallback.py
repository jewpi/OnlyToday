"""kfes 페이지 없는 tourapi 행사 → 네이버 검색 링크로 폴백 (임시, detailCommon2 homepage로 교체 예정)"""
import sys, os, json
from urllib.parse import quote
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT event_id, title, payload FROM events WHERE source='tourapi'").fetchall()
fixed = 0
for eid, title, p in rows:
    d = json.loads(p)
    if d.get("kfes_ok") is False:
        d["source_url"] = f"https://search.naver.com/search.naver?query={quote(title)}"
        conn.execute("UPDATE events SET payload=? WHERE event_id=?", (json.dumps(d, ensure_ascii=False), eid))
        fixed += 1
conn.commit(); conn.close()
print(f"폴백 적용: {fixed}건")