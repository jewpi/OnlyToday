"""TourAPI source_url 템플릿 교체 (ms_detail → kfes/fstvlDetail, cmsCntntsId) — 기존 레코드 일괄"""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT event_id, payload FROM events WHERE source='tourapi'").fetchall()
fixed = 0
for eid, p in rows:
    d = json.loads(p)
    cid = eid.split(":", 1)[1]                       # "tourapi:2748395" → "2748395"
    new_url = f"https://korean.visitkorea.or.kr/kfes/detail/fstvlDetail.do?cmsCntntsId={cid}"
    if d.get("source_url") != new_url:
        d["source_url"] = new_url
        conn.execute("UPDATE events SET payload=? WHERE event_id=?", (json.dumps(d, ensure_ascii=False), eid))
        fixed += 1
conn.commit(); conn.close()
print(f"수정 완료: {fixed}건")