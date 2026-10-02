# scripts/final_check.py
import sys, os, sqlite3, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT payload FROM events WHERE source='kopis'").fetchall()
checked = has_relates = 0
for (p,) in rows:
    rd = json.loads(p).get("raw_data", {})
    if rd.get("detail_checked"):
        checked += 1
        if rd.get("relates"):
            has_relates += 1
print(f"detail_checked: {checked}건 / relates 있음: {has_relates}건 (전체 {len(rows)}건)")