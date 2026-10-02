"""KOPIS source_url 파라미터 수정 (mt20id→mt20Id, menuId 추가) — 기존 레코드 일괄"""
import sys, os, json, re
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT event_id, payload FROM events WHERE source='kopis'").fetchall()
fixed = 0
for eid, p in rows:
    d = json.loads(p)
    url = d.get("source_url") or ""
    m = re.search(r"mt20[iI]d=(PF\d+)", url)
    if m and "menuId=" not in url:
        d["source_url"] = f"https://www.kopis.or.kr/por/db/pblprfr/pblprfrView.do?menuId=MNU_00020&mt20Id={m.group(1)}"
        conn.execute("UPDATE events SET payload=? WHERE event_id=?", (json.dumps(d, ensure_ascii=False), eid))
        fixed += 1
conn.commit(); conn.close()
print(f"수정 완료: {fixed}건")