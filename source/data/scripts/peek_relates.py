import sys, os, sqlite3, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT title, payload FROM events WHERE source='kopis'").fetchall()

checked = has_relates = 0
samples = []
for title, p in rows:
    d = json.loads(p)
    if d.get("detail_checked"):
        checked += 1
        rel = d.get("relates")
        if rel:
            has_relates += 1
            if len(samples) < 3:
                samples.append((title, rel))

print(f"detail_checked=True: {checked}건 / 그중 relates 있음: {has_relates}건 (검사 {len(rows)}건 중)")
for t, r in samples:
    print(" ", t, "→", r)