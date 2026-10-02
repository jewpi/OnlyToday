# scripts/peek_one.py
import sys, os, sqlite3, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT title, payload FROM events WHERE source='kopis' AND title LIKE '%사과가 쿵%'").fetchall()
for title, p in rows:
    d = json.loads(p)
    print(title)
    print("raw_data keys:", list(d.get("raw_data", {}).keys()))