# scripts/peek_raw_keys.py
import sys, os, sqlite3, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import config

conn = sqlite3.connect(config.DB_PATH)
row = conn.execute(
    "SELECT title, payload FROM events WHERE source='kopis' AND end_date <= date('now', '+7 day') LIMIT 1"
).fetchone()
if row:
    title, p = row
    d = json.loads(p)
    print(title)
    print("payload 최상위 키들:", list(d.keys()))
    print("raw_data 안의 키들:", list(d.get("raw_data", {}).keys()) if isinstance(d.get("raw_data"), dict) else "raw_data 없음/dict 아님")
else:
    print("D-7 이내 kopis 레코드 없음")